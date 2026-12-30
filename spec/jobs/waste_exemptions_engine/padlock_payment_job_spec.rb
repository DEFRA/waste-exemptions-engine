# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe PadlockPaymentJob do
    describe ".perform_now" do
      subject(:perform_now) { described_class.perform_now(payment_uuid: payment.payment_uuid, user_id: "12345") }

      let(:transient_registration) { create(:new_charged_registration, order: build(:order, :with_charge_detail)) }
      let(:payment) do
        create(:payment, account: create(:account), order: transient_registration.order, payment_status:)
      end
      let(:payment_status) { "created" }
      let(:padlock_payment_service) { instance_double(PadlockPaymentService, send_payment: true) }

      before { allow(PadlockPaymentService).to receive(:new).and_return(padlock_payment_service) }

      it "sends the payment to Padlock" do
        perform_now
        expect(padlock_payment_service).to have_received(:send_payment).with(payment:, user_id: "12345")
      end

      it "marks the payment as started" do
        expect { perform_now }.to change { payment.reload.payment_status }.from("created").to("started")
      end

      context "when the agent cancelled before the job started" do
        let(:payment_status) { "cancelled" }

        it "does not send the payment to Padlock" do
          perform_now
          expect(padlock_payment_service).not_to have_received(:send_payment)
        end
      end

      context "when the agent cancels while the payment is being sent" do
        before do
          allow(padlock_payment_service).to receive(:send_payment) { payment.update(payment_status: "cancelled") }
        end

        it "leaves the payment as cancelled" do
          perform_now
          expect(payment.reload.payment_status).to eq("cancelled")
        end
      end

      context "when the payment cannot be sent" do
        before do
          allow(padlock_payment_service).to receive(:send_payment).and_raise(PadlockPaymentService::AgentNotOnCallError)
          allow(Rails.logger).to receive(:error)
        end

        it "marks the payment as an error" do
          expect { perform_now }.to change { payment.reload.payment_status }.from("created").to("error")
        end

        it "logs the error" do
          perform_now
          expect(Rails.logger).to have_received(:error).with(/Error sending payment to Padlock: .*AgentNotOnCallError/)
        end
      end
    end
  end
end
