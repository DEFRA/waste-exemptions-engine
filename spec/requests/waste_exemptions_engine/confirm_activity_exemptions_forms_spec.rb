# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe "Confirm Activity Exemptions Forms" do
    it_behaves_like "GET form", :confirm_activity_exemptions_form, "/your-selected-exemptions"
    it_behaves_like "POST form", :confirm_activity_exemptions_form, "/your-selected-exemptions" do
      let(:form_data) { { temp_confirm_exemptions: "true" } }
      let(:invalid_form_data) { [{ temp_confirm_exemptions: nil }] }
    end

    describe "regulatory reform content" do
      let(:form) { build(:confirm_activity_exemptions_form) }

      before { get "/waste_exemptions_engine/#{form.token}/your-selected-exemptions" }

      it "displays the record keeping banner" do
        expect(response.body).to include("You must keep a record of all your waste activity.")
      end
    end

    context "when adding exemptions in the new charged registration flow" do
      let(:confirm_activity_exemptions_form) { build(:new_charged_registration_flow_confirm_activity_exemptions_form) }

      before do
        create_list(:exemption, 5)
        confirm_activity_exemptions_form.transient_registration.update(temp_exemptions: WasteExemptionsEngine::Exemption.limit(5).pluck(:id))
      end

      it "directs to confirm activity exemptions form when submitted" do
        post "/waste_exemptions_engine/#{confirm_activity_exemptions_form.token}/your-selected-exemptions",
             params: { confirm_activity_exemptions_form: { temp_confirm_exemptions: "true" } }

        expect(response).to redirect_to(is_multisite_registration_forms_path(confirm_activity_exemptions_form.token))
      end
    end
  end
end
