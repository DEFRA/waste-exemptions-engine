# frozen_string_literal: true

module WasteExemptionsEngine
  class PadlockPaymentJob < ApplicationJob
    def perform(payment_uuid:, user_id:)
      payment = Payment.find_by!(payment_uuid:)
      # The agent may have cancelled before the job started
      return unless payment.payment_status == Payment::PAYMENT_STATUS_CREATED

      PadlockPaymentService.new(payment.order.order_owner, payment.order).send_payment(payment:, user_id:)
      # The PADLOCK panel is open, so the card details can now be entered
      mark(payment, Payment::PAYMENT_STATUS_STARTED)
    rescue StandardError => e
      Rails.logger.error "Error sending payment to Padlock: #{e.class}: #{e.message} (#{e.backtrace&.first})"
      mark(payment, Payment::PAYMENT_STATUS_ERROR) if payment
    end

    private

    # Only while still "created": the agent may have cancelled in the meantime
    def mark(payment, status)
      Payment.where(id: payment.id, payment_status: Payment::PAYMENT_STATUS_CREATED)
             .update_all(payment_status: status, updated_at: Time.zone.now)
    end
  end
end
