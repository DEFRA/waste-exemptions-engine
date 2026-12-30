# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe "Payment Summary Forms" do
    let(:form) { build(:payment_summary_form) }

    before do
      form.transient_registration.order = build(:order)
    end

    describe "GET payment_summary_form" do
      let(:request_path) { "/waste_exemptions_engine/#{form.token}/payment-summary" }

      it "renders the appropriate template", :vcr do
        get request_path
        expect(response).to render_template("waste_exemptions_engine/payment_summary_forms/new")
      end

      it "returns a 200 status code", :vcr do
        get request_path
        expect(response).to have_http_status(:ok)
      end

      it "returns W3C valid HTML content", :vcr, :ignore_hidden_autocomplete do
        get request_path
        expect(response.body).to have_valid_html
      end

      # Guards against skipping straight to payment from an earlier (flexible) step - see RUBY-4386
      context "when the registration is in an earlier workflow state" do
        let(:transient_registration) { create(:new_charged_registration, workflow_state: "exemptions_summary_form") }
        let(:request_path) { "/waste_exemptions_engine/#{transient_registration.token}/payment-summary" }

        status_code = WasteExemptionsEngine::ApplicationController::UNSUCCESSFUL_REDIRECTION_CODE

        it "responds with a #{status_code} status code" do
          get request_path
          expect(response.code).to eq(status_code.to_s)
        end

        it "redirects to the form for the current workflow state" do
          get request_path
          expect(response).to redirect_to(new_exemptions_summary_form_path(transient_registration.token))
        end

        it "does not update the workflow state" do
          get request_path
          expect(transient_registration.reload.workflow_state).to eq("exemptions_summary_form")
        end
      end
    end

    describe "POST payment_summary_form" do
      let(:request_path) { "/waste_exemptions_engine/#{form.token}/payment-summary" }
      let(:request_body) do
        {
          payment_summary_form: {
            token: form.token,
            temp_payment_method: "card"
          }
        }
      end

      status_code = WasteExemptionsEngine::ApplicationController::SUCCESSFUL_REDIRECTION_CODE

      it "responds to the POST request with a #{status_code} status code" do
        post request_path, params: request_body
        expect(response.code).to eq(status_code.to_s)
      end

      context "when Padlock payments are enabled" do
        let(:padlock_payment_service) { instance_double(PadlockPaymentService) }
        let(:user) { double("user", email: "agent@example.com") } # rubocop:disable RSpec/VerifiedDoubles

        before do
          allow(WasteExemptionsEngine.configuration).to receive(:host_is_back_office?).and_return(true)
          allow(FeatureToggle).to receive(:active?).and_call_original
          allow(FeatureToggle).to receive(:active?).with(:enable_padlock_payments).and_return(true)
          allow_any_instance_of(PaymentSummaryFormsController).to receive(:current_user).and_return(user) # rubocop:disable RSpec/AnyInstance
          allow(PadlockPaymentService).to receive(:new).and_return(padlock_payment_service)
        end

        context "when the payment is prepared" do
          let(:payment) { build(:payment) }

          before { allow(padlock_payment_service).to receive(:prepare).and_return([payment, "12345"]) }

          it "sends the payment to Padlock in the background" do
            expect { post request_path, params: request_body }
              .to have_enqueued_job(PadlockPaymentJob).with(payment_uuid: payment.payment_uuid, user_id: "12345")
          end

          it "redirects to the payment status page" do
            post request_path, params: request_body
            expect(response).to redirect_to(new_payment_status_form_path(form.token))
          end
        end

        context "when the payment cannot be sent to Padlock" do
          before do
            allow(padlock_payment_service).to receive(:prepare).and_raise(error)

            post request_path, params: request_body
          end

          context "when there is no Storm account for the agent" do
            let(:error) { PadlockPaymentService::AgentNotFoundError }

            it { expect(response).to redirect_to(new_payment_summary_form_path(form.token)) }
            it { expect(flash[:error]).to eq("You are not logged in to your account") }
            it { expect(flash[:error_details]).to eq("There is no Storm account linked to this back office account.") }
          end

          context "when there is any other error" do
            let(:error) { StandardError }

            it { expect(response).to redirect_to(new_payment_summary_form_path(form.token)) }
            it { expect(flash[:error]).to eq("A problem with your payment") }

            it "shows the general Padlock error" do
              expect(flash[:error_details])
                .to eq("The payment could not be sent to Padlock. Please try again or select a different payment method.")
            end
          end
        end
      end

      context "when submitting invalid data" do
        let(:invalid_request_body) do
          {
            payment_summary_form: {
              token: form.token,
              temp_payment_method: "invalid"
            }
          }
        end

        before do
          post request_path, params: invalid_request_body
        end

        it "renders the form again" do
          expect(response).to render_template("waste_exemptions_engine/payment_summary_forms/new")
        end

        it "displays error messages" do
          expect(response.body).to include("There is a problem")
        end
      end
    end
  end
end
