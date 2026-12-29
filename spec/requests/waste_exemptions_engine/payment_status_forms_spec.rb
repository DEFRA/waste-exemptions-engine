# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe "Payment Status Forms" do
    let(:transient_registration) do
      create(:new_charged_registration,
             order: build(:order, :with_charge_detail),
             workflow_state: "payment_status_form",
             workflow_history: ["payment_summary_form"])
    end
    let(:token) { transient_registration.token }
    let(:account) { create(:registration, account: build(:account)).account }
    let(:payment) { create(:payment, account:, order: transient_registration.order, payment_status: "started") }

    shared_examples "returns to payment summary with an error" do |title, details|
      it { expect(response).to redirect_to(new_payment_summary_form_path(token)) }
      it { expect(flash[:error]).to eq(title) }
      it { expect(flash[:error_details]).to eq(details) }
    end

    describe "POST cancel" do
      before { post cancel_payment_status_forms_path(token:, uuid: payment.payment_uuid) }

      it_behaves_like "returns to payment summary with an error",
                      "Payment has been cancelled",
                      "Try again or use a different payment method."
    end

    describe "POST check" do
      let(:payment_details_service) { instance_double(GovpayPaymentDetailsService, govpay_payment_status:) }

      before do
        allow(GovpayPaymentDetailsService).to receive(:new).and_return(payment_details_service)
        post check_payment_status_forms_path(token:, uuid: payment.payment_uuid)
      end

      context "when GOV.UK Pay reports that the payment failed" do
        let(:govpay_payment_status) { "failed" }

        it_behaves_like "returns to payment summary with an error",
                        "A problem with your payment",
                        "Your payment has been refused. Please try again or select a different payment method."
      end

      context "when GOV.UK Pay reports an error" do
        let(:govpay_payment_status) { "error" }

        it_behaves_like "returns to payment summary with an error",
                        "A problem with your payment",
                        "An error has occurred and your payment has not been processed. " \
                        "Please try again or select a different payment method."
      end
    end
  end
end
