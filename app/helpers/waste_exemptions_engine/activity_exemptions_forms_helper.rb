# frozen_string_literal: true

module WasteExemptionsEngine
  module ActivityExemptionsFormsHelper
    WITHDRAWN_EXEMPTION_CODES = %w[T8 T9 U16].freeze
    NEW_CONDITIONS_EXEMPTION_CODES = %w[U1 T4 T6 T12 D7 S1 S2].freeze

    def selected_activity_exemptions(transient_registration)
      WasteExemptionsEngine::Exemption.for_waste_activities(transient_registration.temp_waste_activities)
    end

    def exemption_charge_display(exemption)
      band = exemption.band
      return "£0" unless band&.charged?

      initial = format_pence_as_pounds(band.initial_compliance_charge.charge_amount)
      return "£#{initial}" unless band.discount_possible?

      additional = format_pence_as_pounds(band.additional_compliance_charge.charge_amount)
      "£#{initial} (£#{additional})"
    end

    def farming_exemption?(exemption)
      farming_exemption_ids.include?(exemption.id.to_s)
    end

    def exemption_due_to_be_withdrawn?(exemption)
      WITHDRAWN_EXEMPTION_CODES.include?(exemption.code)
    end

    def exemption_has_new_conditions?(exemption)
      NEW_CONDITIONS_EXEMPTION_CODES.include?(exemption.code)
    end

    def farming_capped_charge_amount
      bucket = WasteExemptionsEngine::Bucket.farmer_bucket
      return "£0" unless bucket&.initial_compliance_charge

      "£#{format_pence_as_pounds(bucket.initial_compliance_charge.charge_amount)}"
    end

    def farming_exemption_ids
      @farming_exemption_ids ||= begin
        farmer_bucket = WasteExemptionsEngine::Bucket.farmer_bucket
        farmer_bucket ? farmer_bucket.exemption_ids : []
      end
    end

    private

    def format_pence_as_pounds(pence)
      WasteExemptionsEngine::CurrencyConversionService.convert_pence_to_pounds(pence, hide_pence_if_zero: true)
    end
  end
end
