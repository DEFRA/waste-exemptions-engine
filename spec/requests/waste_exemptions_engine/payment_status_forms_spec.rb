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

    shared_examples "stays on the payment status page with an error" do |title|
      it { expect(response).to redirect_to(new_payment_status_form_path(token)) }
      it { expect(flash[:error]).to eq(title) }
      it { expect(transient_registration.reload.workflow_state).to eq("payment_status_form") }
    end

    shared_examples "completes the registration" do
      it { expect(response).to redirect_to(new_registration_complete_form_path(token)) }
      it { expect(transient_registration.reload.workflow_state).to eq("registration_complete_form") }
    end

    describe "GET new" do
      before do
        payment.update(payment_status:)
        get new_payment_status_form_path(token)
      end

      %w[created started].each do |status|
        context "when the payment status is #{status}" do
          let(:payment_status) { status }

          it { expect(response).to have_http_status(:ok) }
          it { expect(response).to render_template("waste_exemptions_engine/payment_status_forms/new") }
          it { expect(response.body).to include("data-status=\"#{status}\"") }
        end
      end

      context "when the payment could not be sent to Padlock" do
        let(:payment_status) { "error" }

        it_behaves_like "returns to payment summary with an error",
                        "There is a problem",
                        "You must be logged in to Storm and on a call with the customer to take payment."
      end

      context "when the webhook has recorded a successful payment" do
        let(:payment_status) { "success" }

        it_behaves_like "completes the registration"
      end

      context "when the webhook has recorded a failed payment" do
        let(:payment_status) { "failed" }

        it_behaves_like "returns to payment summary with an error",
                        "Payment has been refused",
                        "Try again or use a different payment method."
      end
    end

    describe "GET poll" do
      it "returns the payment status" do
        get poll_payment_status_forms_path(token:, uuid: payment.payment_uuid)

        expect(response.parsed_body).to eq("status" => "started")
      end

      it "does not find a payment that belongs to another registration" do
        other_payment = create(:payment, account:, order: create(:order))

        expect { get poll_payment_status_forms_path(token:, uuid: other_payment.payment_uuid) }
          .to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "POST cancel" do
      let(:cancel_request) { post cancel_payment_status_forms_path(token:, uuid: payment.payment_uuid) }

      context "when the GOV.UK Pay payment has not been created yet" do
        before do
          payment.update(govpay_id: nil)
          cancel_request
        end

        it_behaves_like "returns to payment summary with an error",
                        "Payment has been cancelled",
                        "Try again or use a different payment method."

        it { expect(payment.reload.payment_status).to eq("cancelled") }
      end

      context "when the GOV.UK Pay payment has been created" do
        let(:govpay_api) { instance_double(DefraRubyGovpay::API) }

        before do
          payment.update(govpay_id: "govpay123")
          allow(DefraRubyGovpay::API).to receive(:new).and_return(govpay_api)
        end

        context "when GOV.UK Pay cancels the payment" do
          before do
            allow(govpay_api).to receive(:send_request)
            cancel_request
          end

          it "cancels the payment in GOV.UK Pay" do
            expect(govpay_api).to have_received(:send_request)
              .with(method: :post, path: "/payments/govpay123/cancel", is_moto: true)
          end

          it { expect(payment.reload.payment_status).to eq("cancelled") }
        end

        context "when GOV.UK Pay refuses because the payment has already succeeded" do
          before do
            allow(govpay_api).to receive(:send_request).and_raise(DefraRubyGovpay::GovpayApiError)
            allow(GovpayPaymentDetailsService)
              .to receive(:new).and_return(instance_double(GovpayPaymentDetailsService, govpay_payment_status: "success"))
            cancel_request
          end

          it_behaves_like "completes the registration"

          it { expect(payment.reload.payment_status).to eq("success") }
        end
      end
    end

    describe "POST check" do
      let(:payment_details_service) { instance_double(GovpayPaymentDetailsService, govpay_payment_status:) }
      let(:govpay_payment_status) { "started" }
      let(:payment_status) { "started" }

      before do
        allow(GovpayPaymentDetailsService).to receive(:new).and_return(payment_details_service)
        payment.update(payment_status:)
        post check_payment_status_forms_path(token:, uuid: payment.payment_uuid)
      end

      context "when the payment is still being sent to Padlock" do
        let(:payment_status) { "created" }

        it_behaves_like "stays on the payment status page with an error",
                        "The payment is still being sent to Padlock"
      end

      context "when the payment could not be sent to Padlock" do
        let(:payment_status) { "error" }

        it_behaves_like "returns to payment summary with an error",
                        "There is a problem",
                        "You must be logged in to Storm and on a call with the customer to take payment."
      end

      context "when GOV.UK Pay reports that the payment succeeded" do
        let(:govpay_payment_status) { "success" }

        it_behaves_like "completes the registration"

        it { expect(payment.reload.payment_status).to eq("success") }
      end

      context "when GOV.UK Pay reports that the payment is pending" do
        let(:govpay_payment_status) { "started" }

        it_behaves_like "stays on the payment status page with an error",
                        "The payment has not come through yet"
      end

      context "when GOV.UK Pay cannot be reached" do
        let(:payment_details_service) do
          instance_double(GovpayPaymentDetailsService).tap do |service|
            allow(service).to receive(:govpay_payment_status).and_raise(DefraRubyGovpay::GovpayApiError)
          end
        end

        it_behaves_like "stays on the payment status page with an error",
                        "The payment status could not be checked"
      end

      context "when GOV.UK Pay reports that the payment failed" do
        let(:govpay_payment_status) { "failed" }

        it_behaves_like "returns to payment summary with an error",
                        "Payment has been refused",
                        "Try again or use a different payment method."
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
