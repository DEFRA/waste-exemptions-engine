# frozen_string_literal: true

module WasteExemptionsEngine
  module CanSetRegistrationReference
    extend ActiveSupport::Concern

    private

    # create a placeholder registration so we can include the reference in the Govpay payment receipt
    def set_registration_reference
      return if @transient_registration.reference.present?

      placeholder_registration = Registration.create!(account: Account.new, placeholder: true)
      @transient_registration.update(reference: placeholder_registration.reference)
    end
  end
end
