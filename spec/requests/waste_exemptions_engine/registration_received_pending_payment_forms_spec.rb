# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe "Registration Received Pending Payment Forms" do
    let(:form) { build(:registration_received_pending_payment_form) }

    it_behaves_like "GET form", :registration_received_pending_payment_form, "/registration-received-pending-payment"

    context "with a charged registration" do
      let(:transient_registration) do
        create(:new_charged_registration_by_bank_transfer, :complete,
               exemptions: create_list(:exemption, 2),
               workflow_state: "registration_received_pending_payment_form")
      end

      before do
        transient_registration.update(order: create(:order, :with_charge_detail))
        allow(RegistrationPendingBankTransferEmailService).to receive(:run)
      end

      it "shows the bank details for a pending registration" do
        get "/waste_exemptions_engine/#{transient_registration.token}/registration-received-pending-payment"

        aggregate_failures do
          expect(response).to have_http_status(:ok)
          expect(Registration.last.registration_exemptions).to be_present.and all(have_attributes(state: "pending"))
        end
      end
    end

    it_behaves_like "unable to POST form", :registration_received_pending_payment_form, "/registration-received-pending-payment"
  end
end
