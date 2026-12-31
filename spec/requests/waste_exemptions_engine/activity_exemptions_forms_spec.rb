# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe "Activity Exemptions Forms" do
    include_context "farm bucket"

    it_behaves_like "GET form", :activity_exemptions_form, "/select-waste-exemptions"
    it_behaves_like "POST form", :activity_exemptions_form, "/select-waste-exemptions" do
      let(:form_data) { { temp_exemptions: Exemption.limit(5).pluck(:id) } }
      let(:invalid_form_data) { [{ temp_exemptions: nil }] }
    end

    describe "regulatory reform content" do
      let(:form) { build(:activity_exemptions_form) }
      let(:exemption) { create(:exemption, code:, waste_activity: create(:waste_activity)) }
      let(:code) { "U2" }
      let(:withdrawn_text) { "#{code} exemption is being withdrawn." }
      let(:new_conditions_text) { "You must comply with new #{code} exemption conditions by 6 July 2027" }

      before do
        form.transient_registration.update(temp_waste_activities: [exemption.waste_activity_id])

        get "/waste_exemptions_engine/#{form.token}/select-waste-exemptions"
      end

      it "displays the record keeping banner" do
        expect(response.body).to include("You must keep a record of all your waste activity.")
      end

      it "does not display the withdrawn or new conditions content for other exemptions" do
        expect(response.body).not_to include(withdrawn_text, new_conditions_text)
      end

      context "when the exemption is being withdrawn" do
        let(:code) { "T8" }

        it "only displays the withdrawn content", :aggregate_failures do
          expect(response.body).to include(withdrawn_text)
          expect(response.body).not_to include(new_conditions_text)
        end
      end

      context "when the exemption has new conditions" do
        let(:code) { "T12" }

        it "only displays the new conditions content", :aggregate_failures do
          expect(response.body).to include(new_conditions_text)
          expect(response.body).not_to include(withdrawn_text)
        end
      end
    end

    context "when adding exemptions in the new charged registration flow" do
      let(:activity_exemptions_form) { build(:new_charged_registration_flow_activity_exemptions_form) }

      it "directs to confirm activity exemptions form when submitted" do
        post "/waste_exemptions_engine/#{activity_exemptions_form.token}/select-waste-exemptions",
             params: { activity_exemptions_form: { temp_exemptions: WasteExemptionsEngine::Exemption.limit(5).pluck(:id) } }

        expect(response).to redirect_to(confirm_activity_exemptions_forms_path(activity_exemptions_form.token))
      end
    end
  end
end
