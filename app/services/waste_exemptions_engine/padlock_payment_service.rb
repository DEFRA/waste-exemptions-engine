# frozen_string_literal: true

module WasteExemptionsEngine
  # Takes a back office card payment by phone: creates a GOV.UK Pay MOTO payment and asks
  # Storm Padlock to collect the card details for it on the agent's call.
  class PadlockPaymentService < GovpayPaymentService
    def initiate(agent_email:)
      user_id = DefraRuby::Padlock::UserDetailsService.run(email: agent_email).user_id

      @payment = find_or_create_payment
      govpay_payment = JSON.parse(send_govpay_payment_request(@payment).body)
      @payment.update(govpay_id: govpay_payment["payment_id"])

      body = DefraRuby::Padlock::BuildPaymentRequestBodyService.run(
        user_id: user_id,
        amount: order.total_charge_amount,
        payment_id: govpay_payment["payment_id"],
        one_time_token: govpay_payment.dig("_links", "auth_url_post", "params", "one_time_token"),
        transaction_reference: @payment.payment_uuid,
        description: payment_description
      )
      DefraRuby::Padlock::InitiatePaymentService.run(body: body)
    end

    private

    def payment_params(payment)
      {
        amount: order.total_charge_amount,
        reference: payment.payment_uuid,
        description: payment_description,
        moto: true,
        authorisation_mode: "moto_api"
      }
    end

    def payment_description
      "Your Waste Exemptions Registration #{@transient_registration.reference}"
    end
  end
end
