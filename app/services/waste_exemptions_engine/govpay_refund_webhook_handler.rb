# frozen_string_literal: true

module WasteExemptionsEngine
  class GovpayRefundWebhookHandler < BaseService
    attr_accessor :govpay_payment_id, :webhook_body, :refund

    def run(govpay_webhook_body)
      @webhook_body = govpay_webhook_body&.deep_symbolize_keys

      @govpay_payment_id = webhook_body[:resource_id]

      # Zero means we already hold the refund, so this webhook confirms it rather than reporting a new one.
      return update_pending_refund if refunded_amount.zero?

      unless -refunded_amount < max_refundable
        log_refund_exceeds_maximum
        return
      end

      result = DefraRubyGovpay::WebhookRefundService.run(webhook_body)

      create_refund

      Rails.logger.info "Recorded refund #{refund.id}, amount #{refunded_amount} for " \
                        "payment #{govpay_payment_id}, registration #{registration.reference}"

      result
    rescue StandardError => e
      msg = "Error processing refund webhook for payment #{govpay_payment_id}"
      Rails.logger.error "#{msg}: #{e}"
      Airbrake.notify msg, e
      raise
    end

    private

    def log_refund_exceeds_maximum
      Rails.logger.warn "Webhook refund amount #{webhook_refund_amount} " \
                        "minus previous total refund amount #{amount_already_refunded} exceeds maximum " \
                        "refundable amount #{max_refundable} on payment #{@original_payment.govpay_id}"
    end

    def update_pending_refund
      @refund = pending_refund

      if refund.blank?
        Rails.logger.info "No refund to record or update for payment #{govpay_payment_id} from refund webhook"
        return
      end

      previous_status = refund.payment_status

      result = DefraRubyGovpay::WebhookRefundService.run(webhook_body, previous_status: previous_status)

      refund.update!(payment_status: result[:status])

      Rails.logger.info "Updated status from #{previous_status} to #{refund.payment_status} for refund " \
                        "#{refund.id}, payment #{govpay_payment_id}, registration #{registration.reference}"

      result
    end

    def pending_refund
      @pending_refund ||= Payment.where(
        payment_type: Payment::PAYMENT_TYPE_REFUND,
        payment_status: Payment::PAYMENT_STATUS_SUBMITTED,
        refunded_payment_govpay_id: govpay_payment_id
      ).order(:created_at).last
    end

    def original_payment
      @original_payment ||= Payment.find_by(
        payment_type: Payment::PAYMENT_TYPE_GOVPAY,
        payment_status: Payment::PAYMENT_STATUS_SUCCESS,
        govpay_id: govpay_payment_id
      ) || handle_payment_not_found
    end

    def registration
      @registration ||= original_payment&.account&.registration
    end

    def handle_payment_not_found
      message = "Govpay payment not found for govpay_id #{govpay_payment_id}"
      Rails.logger.error message
      Airbrake.notify message
      raise ArgumentError, message
    end

    def webhook_refund_amount
      @webhook_refund_amount ||= webhook_body.dig(:resource, :refund_summary, :amount_submitted)
    end

    def max_refundable
      @max_refundable ||= original_payment.payment_amount + amount_already_refunded
    end

    # An unsuccessful refund took no money, so it must not count towards what has been refunded.
    def amount_already_refunded
      @amount_already_refunded ||= Payment.where(
        payment_type: Payment::PAYMENT_TYPE_REFUND,
        payment_status: [Payment::PAYMENT_STATUS_SUCCESS, Payment::PAYMENT_STATUS_SUBMITTED],
        refunded_payment_govpay_id: govpay_payment_id
      ).sum(&:payment_amount)
    end

    def refunded_amount
      # The amount_submitted from the webhook body minus all refund amounts
      # previously recorded (refund amounts are negative)
      @refunded_amount ||= webhook_refund_amount + amount_already_refunded
    end

    def create_refund
      @refund = Payment.create!(
        refunded_payment_govpay_id: original_payment.govpay_id,
        payment_type: Payment::PAYMENT_TYPE_REFUND,
        payment_amount: -refunded_amount,
        payment_status: Payment::PAYMENT_STATUS_SUCCESS,
        account_id: original_payment.account_id,
        reference: "#{original_payment.reference}/REFUND",
        payment_uuid: SecureRandom.uuid,
        comments: "govpay refund",
        associated_payment: original_payment
      )
    end
  end
end
