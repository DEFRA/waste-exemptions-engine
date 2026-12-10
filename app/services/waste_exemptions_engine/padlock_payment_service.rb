# frozen_string_literal: true

module WasteExemptionsEngine
  # Takes a back office card payment by phone: creates a GOV.UK Pay MOTO payment and asks
  # Storm Padlock to collect the card details for it on the agent's call.
  class PadlockPaymentService < GovpayPaymentService
    # No Storm user has the agent's email address
    class AgentNotFoundError < StandardError; end

    # Padlock refuses the payment because the agent is not on a call in Storm DTA
    class AgentNotOnCallError < StandardError; end

    def initiate(agent_email:)
      user_id = find_storm_user_id(agent_email)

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
      send_to_padlock(body)
    end

    private

    # Padlock responds with 404 when no Storm user has this email address
    def find_storm_user_id(agent_email)
      DefraRuby::Padlock::UserDetailsService.run(email: agent_email).user_id
    rescue DefraRuby::Padlock::ApiError => e
      raise AgentNotFoundError, e.message if e.status == 404

      raise
    end

    # With checkUserReadyForPayment, Padlock responds with 404 when the agent is not on a call
    def send_to_padlock(body)
      DefraRuby::Padlock::InitiatePaymentService.run(body: body)
    rescue DefraRuby::Padlock::ApiError => e
      raise AgentNotOnCallError, e.message if e.status == 404

      raise
    end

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
