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
      let(:withdrawn_text) { "U16, T8 and T9 exemptions are being withdrawn." }
      let(:new_conditions_text) { "You must get ready to comply with new conditions" }
      let(:link_text) { "Read about" }
      let(:code) { "U2" }

      before do
        form.transient_registration.update(temp_exemptions: [create(:exemption, code:).id])

        get "/waste_exemptions_engine/#{form.token}/your-selected-exemptions"
      end

      it "displays the record keeping banner" do
        expect(response.body).to include("You must keep a record of all your waste activity.")
      end

      it "does not display the withdrawn or new conditions content for other exemptions" do
        expect(response.body).not_to include(withdrawn_text, new_conditions_text, link_text)
      end

      context "when a withdrawn exemption is selected" do
        let(:code) { "T9" }

        it "only displays the withdrawn content", :aggregate_failures do
          expect(response.body).to include(withdrawn_text, link_text)
          expect(response.body).not_to include(new_conditions_text)
        end
      end

      context "when an exemption with new conditions is selected" do
        let(:code) { "S1" }

        it "only displays the new conditions content", :aggregate_failures do
          expect(response.body).to include(new_conditions_text, link_text)
          expect(response.body).not_to include(withdrawn_text)
        end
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
