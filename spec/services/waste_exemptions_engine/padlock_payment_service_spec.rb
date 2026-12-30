# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe PadlockPaymentService do
    subject(:service) { described_class.new(transient_registration, order) }

    let(:placeholder_registration) { create(:registration, placeholder: true, account: build(:account)) }
    let(:transient_registration) do
      create(:new_charged_registration,
             order: build(:order, :with_charge_detail),
             reference: placeholder_registration.reference)
    end
    let(:order) { transient_registration.order }
    let(:not_found_error) { DefraRuby::Padlock::ApiError.new("Not Found", status: 404) }
    let(:other_error) { DefraRuby::Padlock::ApiError.new("Bad Gateway", status: 502) }

    describe "#prepare" do
      subject(:prepare) { service.prepare(agent_email: "agent@example.com") }

      context "when the agent has a Storm account" do
        let(:storm_user) { instance_double(DefraRuby::Padlock::UserResponse, user_id: "12345") }

        before { allow(DefraRuby::Padlock::UserDetailsService).to receive(:run).and_return(storm_user) }

        it "looks the agent up by email address" do
          prepare
          expect(DefraRuby::Padlock::UserDetailsService).to have_received(:run).with(email: "agent@example.com")
        end

        it "creates a payment for the order" do
          expect { prepare }.to change { Payment.where(order:, payment_status: "created").count }.by(1)
        end

        it "returns the payment and the Storm user ID" do
          expect(prepare).to eq([Payment.find_by(order:), "12345"])
        end

        it "clears the GOV.UK Pay ID of a reused payment" do
          payment, = service.prepare(agent_email: "agent@example.com")
          payment.update(govpay_id: "old-id")

          expect { prepare }.to change { payment.reload.govpay_id }.from("old-id").to(nil)
        end
      end

      context "when the agent has no Storm account" do
        before { allow(DefraRuby::Padlock::UserDetailsService).to receive(:run).and_raise(not_found_error) }

        it { expect { prepare }.to raise_error(described_class::AgentNotFoundError) }
      end

      context "when Padlock responds with another error" do
        before { allow(DefraRuby::Padlock::UserDetailsService).to receive(:run).and_raise(other_error) }

        it { expect { prepare }.to raise_error(other_error) }
      end
    end

    describe "#send_payment" do
      subject(:send_payment) { service.send_payment(payment:, user_id: "12345") }

      let(:payment) { create(:payment, order:, account: placeholder_registration.account) }
      let(:govpay_api) { instance_double(DefraRubyGovpay::API) }
      let(:govpay_response) do
        instance_double(
          RestClient::Response,
          body: {
            payment_id: "govpay123",
            _links: { auth_url_post: { params: { one_time_token: "token123" } } }
          }.to_json
        )
      end

      before do
        allow(WasteExemptionsEngine.configuration).to receive(:host_is_back_office?).and_return(true)
        allow(DefraRubyGovpay::API).to receive(:new).and_return(govpay_api)
        allow(govpay_api).to receive(:send_request).and_return(govpay_response)
        allow(DefraRuby::Padlock::InitiatePaymentService).to receive(:run).and_return(true)
      end

      it "creates a GOV.UK Pay payment that Padlock can authorise" do
        send_payment

        expect(govpay_api).to have_received(:send_request).with(
          method: :post,
          path: "/payments",
          is_moto: true,
          params: {
            amount: order.total_charge_amount,
            reference: payment.payment_uuid,
            description: "Registration number #{placeholder_registration.reference}",
            moto: true,
            authorisation_mode: "moto_api"
          }
        )
      end

      it "stores the GOV.UK Pay ID on the payment" do
        send_payment
        expect(payment.reload.govpay_id).to eq("govpay123")
      end

      it "sends the GOV.UK Pay payment to Padlock" do
        send_payment

        expect(DefraRuby::Padlock::InitiatePaymentService).to have_received(:run).with(
          body: hash_including(
            userId: "12345",
            padlockData: hash_including(
              transactionAmount: { value: format("%.2f", order.total_charge_amount / 100.0), readonly: true },
              reference: { value: "govpay123", readonly: true },
              oneTimeToken: { value: "token123" },
              TransactionReference: { value: payment.payment_uuid, readonly: true }
            )
          )
        )
      end

      context "when the agent is not on a call" do
        before { allow(DefraRuby::Padlock::InitiatePaymentService).to receive(:run).and_raise(not_found_error) }

        it { expect { send_payment }.to raise_error(described_class::AgentNotOnCallError) }
      end

      context "when Padlock responds with another error" do
        before { allow(DefraRuby::Padlock::InitiatePaymentService).to receive(:run).and_raise(other_error) }

        it { expect { send_payment }.to raise_error(other_error) }
      end
    end
  end
end
