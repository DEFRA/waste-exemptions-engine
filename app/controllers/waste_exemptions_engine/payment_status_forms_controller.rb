# frozen_string_literal: true

module WasteExemptionsEngine
  class PaymentStatusFormsController < FormsController
    def new
      return unless super(PaymentStatusForm, "payment_status_form")

      @payment = Payment.where(order: @transient_registration.order).where.not(govpay_id: nil).order(:id).last
    end

    def check
      return unless set_up_form(PaymentStatusForm, "payment_status_form", params[:token])

      govpay_payment_status = GovpayPaymentDetailsService.new(payment_uuid: payment.payment_uuid, is_moto: true)
                                                         .govpay_payment_status

      @transient_registration.with_lock do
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

    def cancel
      return unless set_up_form(PaymentStatusForm, "payment_status_form", params[:token])

      DefraRubyGovpay::API.new(host_is_back_office: true).send_request(
        method: :post,
        path: "/payments/#{payment.govpay_id}/cancel",
        is_moto: true
      )
      payment.update(payment_status: Payment::PAYMENT_STATUS_CANCELLED)

      form_error_message(:cancel)
      go_back
    end

    private

    def payment
      @payment ||= Payment.find_by!(payment_uuid: params[:uuid], order: @transient_registration.order)
    end

    def respond_to_successful_payment
      GovpayCallbackService.new(payment.payment_uuid).valid_success?
      @transient_registration.next!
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
      flash[:error] = I18n.t(".waste_exemptions_engine.govpay_forms.#{action}.message_title")
      flash[:error_details] = I18n.t(".waste_exemptions_engine.govpay_forms.#{action}.message")
    end
  end
end
