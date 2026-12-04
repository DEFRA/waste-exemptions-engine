# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe "Declaration Forms" do

    it_behaves_like "GET form", :declaration_form, "/declaration"

    it_behaves_like "POST form", :declaration_form, "/declaration" do
      let(:form_data) { { declaration: 1 } }
      let(:invalid_form_data) { [{ declaration: 0 }] }
    end

    describe "GET declaration_form content" do
      let(:declaration_form) { build(:declaration_form) }

      before { get "/waste_exemptions_engine/#{declaration_form.token}/declaration" }

      it "links to the registration rules and guidance in a new tab" do
        expect(response.body).to have_tag("a", text: "Registration rules and guidance",
                                               with: { href: "https://www.gov.uk/government/publications/waste-exemptions-how-to-choose-register-and-pay/registration-rules-and-guidance",
                                                       target: "_blank" })
      end

      it "links to the waste exemption guides in a new tab" do
        expect(response.body).to have_tag("a", text: "WEX guides",
                                               with: { href: "https://www.gov.uk/government/collections/waste-exemption-guides",
                                                       target: "_blank" })
      end
    end
  end
end
