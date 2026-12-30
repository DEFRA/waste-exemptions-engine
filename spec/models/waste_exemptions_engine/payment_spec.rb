# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe Payment do
    describe "payment_status" do
      subject(:payment) do
        build(:payment, account: build(:account), payment_type: payment_type, payment_status: payment_status)
      end

      context "when the payment is a refund" do
        let(:payment_type) { Payment::PAYMENT_TYPE_REFUND }

        Payment::REFUND_STATUSES.each do |status|
          context "with a status of #{status}" do
            let(:payment_status) { status }

            it { is_expected.to be_valid }
          end
        end

        context "with a status only a payment has" do
          let(:payment_status) { Payment::PAYMENT_STATUS_CREATED }

          it { is_expected.not_to be_valid }
        end
      end

      context "when the payment is not a refund" do
        let(:payment_type) { Payment::PAYMENT_TYPE_GOVPAY }
        let(:payment_status) { Payment::PAYMENT_STATUS_CREATED }

        it { is_expected.to be_valid }
      end
    end
  end
end
