# frozen_string_literal: true

module WasteExemptionsEngine
  class PaymentSummaryFormsController < FormsController
    include CanSetRegistrationReference

    def new
      super(PaymentSummaryForm, "payment_summary_form")
    end

    def create
      return unless set_up_form(PaymentSummaryForm, "payment_summary_form", params[:token])
      return render(:new) unless @payment_summary_form.submit(transient_registration_attributes)

      @transient_registration.next_state!
      initiate_padlock_payment if @transient_registration.workflow_state == "payment_status_form"

      redirect_to_correct_form
    end

    private

    def transient_registration_attributes
      params.fetch(:payment_summary_form, {}).permit(:temp_payment_method)
    end

    def initiate_padlock_payment
      set_registration_reference

      payment, user_id = PadlockPaymentService.new(@transient_registration, @transient_registration.order)
                                              .prepare(agent_email: current_user.email)
      PadlockPaymentJob.perform_later(payment_uuid: payment.payment_uuid, user_id:)
    rescue StandardError => e
      Rails.logger.error "Error sending payment to Padlock: #{e.class}: #{e.message} (#{e.backtrace&.first})"
      @transient_registration.previous_valid_state!
      flash[:error] = I18n.t(".waste_exemptions_engine.payment_summary_forms.create.padlock_error_title")
      details_key = e.is_a?(PadlockPaymentService::AgentNotFoundError) ? "padlock_agent_not_found" : "padlock_error"
      flash[:error_details] = I18n.t(".waste_exemptions_engine.payment_summary_forms.create.#{details_key}",
                                     email: current_user.email)
    end
  end
end
