# frozen_string_literal: true

module WasteExemptionsEngine
  class PaymentStatusFormsController < FormsController
    # Final statuses the GOV.UK Pay webhook can record on the payment
    WEBHOOK_OUTCOMES = [Payment::PAYMENT_STATUS_SUCCESS, Payment::PAYMENT_STATUS_FAILED,
                        Payment::PAYMENT_STATUS_CANCELLED].freeze

    def new
      return unless super(PaymentStatusForm, "payment_status_form")

      @payment = Payment.where(order: @transient_registration.order).order(:id).last
      # Set by PadlockPaymentJob when the payment could not be sent
      return respond_to_failed_send if @payment.payment_status == Payment::PAYMENT_STATUS_ERROR
      return unless WEBHOOK_OUTCOMES.include?(@payment.payment_status)

      # The GOV.UK Pay webhook has recorded the outcome, so finish without waiting for "Get payment status"
      @transient_registration.with_lock do
        # A "Get payment status" click may have finished the payment first
        return unless setup_checks_pass?

        respond_to_recorded_outcome
      end
    end

    def check
      return unless set_up_form(PaymentStatusForm, "payment_status_form", params[:token])
      # Set by PadlockPaymentJob when the payment could not be sent
      return respond_to_failed_send if payment.payment_status == Payment::PAYMENT_STATUS_ERROR
      return respond_to_payment_being_sent if payment.payment_status == Payment::PAYMENT_STATUS_CREATED

      respond_to_govpay_status
    end

    def cancel
      return unless set_up_form(PaymentStatusForm, "payment_status_form", params[:token])
      # GOV.UK Pay refuses to cancel a payment that has finished (expired, cancelled in the PADLOCK
      # panel, or paid), so respond to what it says happened instead
      return respond_to_govpay_status unless cancel_govpay_payment

      payment.update(payment_status: Payment::PAYMENT_STATUS_CANCELLED)

      form_error_message(:cancel)
      go_back
    end

    # Polled by payment_status.js, which reloads the page when the status has changed
    def poll
      transient_registration = TransientRegistration.find_by!(token: params[:token])
      payment = Payment.find_by!(payment_uuid: params[:uuid], order: Order.where(order_owner: transient_registration))

      render json: { status: payment.payment_status }
    end

    private

    def payment
      @payment ||= Payment.find_by!(payment_uuid: params[:uuid], order: @transient_registration.order)
    end

    # No GOV.UK Pay payment yet if PadlockPaymentJob has not got that far
    def cancel_govpay_payment
      return true if payment.govpay_id.blank?

      DefraRubyGovpay::API.new(host_is_back_office: true).send_request(
        method: :post,
        path: "/payments/#{payment.govpay_id}/cancel",
        is_moto: true
      )
      true
    rescue DefraRubyGovpay::GovpayApiError => e
      Rails.logger.error "Error cancelling GOV.UK Pay payment for payment uuid #{payment.payment_uuid}: #{e.message}"
      false
    end

    # Asks GOV.UK Pay for the payment's status and finishes the payment if it has an outcome
    def respond_to_govpay_status
      govpay_payment_status = fetch_govpay_payment_status
      return respond_to_status_unavailable if govpay_payment_status.nil?

      @transient_registration.with_lock do
        # The status page may have finished the payment first, from the webhook's outcome
        return unless setup_checks_pass?

        case GovpayPaymentDetailsService.payment_status(govpay_payment_status)
        when :success
          respond_to_successful_payment
        when :pending
          respond_to_pending_payment
        else
          respond_to_unsuccessful_payment(govpay_payment_status)
        end
      end
    end

    # Returns nil when GOV.UK Pay cannot be asked. GovpayPaymentDetailsService logs the error and notifies Airbrake
    def fetch_govpay_payment_status
      GovpayPaymentDetailsService.new(payment_uuid: payment.payment_uuid, is_moto: true).govpay_payment_status
    rescue DefraRubyGovpay::GovpayApiError
      nil
    end

    def respond_to_recorded_outcome
      action = GovpayPaymentDetailsService.payment_status(@payment.payment_status)

      if action == :success
        @transient_registration.next!
        redirect_to_correct_form
      else
        form_error_message(action)
        go_back
      end
    end

    def respond_to_successful_payment
      GovpayCallbackService.new(payment.payment_uuid).valid_success?
      @transient_registration.next!
      redirect_to_correct_form
    end

    def respond_to_failed_send
      flash[:error] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.send_failed_title")
      flash[:error_details] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.send_failed")
      go_back
    end

    def respond_to_payment_being_sent
      flash[:error] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.sending_title")
      flash[:error_details] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.sending")
      redirect_to_correct_form
    end

    def respond_to_status_unavailable
      flash[:error] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.status_unavailable_title")
      flash[:error_details] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.status_unavailable")
      redirect_to_correct_form
    end

    def respond_to_pending_payment
      flash[:error] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.pending_title")
      flash[:error_details] = I18n.t(".waste_exemptions_engine.payment_status_forms.check.pending")
      redirect_to_correct_form
    end

    def respond_to_unsuccessful_payment(govpay_payment_status)
      action = GovpayPaymentDetailsService.payment_status(govpay_payment_status)
      GovpayCallbackService.new(payment.payment_uuid).public_send(:"valid_#{action}?")

      form_error_message(action)
      go_back
    end

    def form_error_message(action)
      flash[:error] = I18n.t(".waste_exemptions_engine.payment_status_forms.#{action}.message_title")
      flash[:error_details] = I18n.t(".waste_exemptions_engine.payment_status_forms.#{action}.message")
    end
  end
end
