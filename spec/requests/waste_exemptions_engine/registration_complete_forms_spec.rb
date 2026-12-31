# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe "Registration Complete Forms" do
    let(:form) { build(:registration_complete_form) }

    it_behaves_like "GET form", :registration_complete_form, "/registration-complete"
    it_behaves_like "unable to POST form", :registration_complete_form, "/registration-complete"

    it "displays the regulatory reform content" do
      get "/waste_exemptions_engine/#{form.token}/registration-complete"

      expect(response.body).to include("Exemptions are changing", "New rules from January 2027")
    end
  end
end
