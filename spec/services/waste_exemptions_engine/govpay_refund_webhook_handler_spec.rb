# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe GovpayRefundWebhookHandler do
    describe ".run" do

      subject(:run_service) { described_class.run(webhook_body) }

      let(:webhook_body) { JSON.parse(file_fixture("govpay/webhook_refund_update_body.json").read) }
      let(:govpay_payment_id) { webhook_body["resource_id"] }

      let(:registration) { create(:registration, :complete, account: build(:account)) }
      let(:order) { create(:order, :with_charge_detail, order_owner: registration.account) }
      let!(:wex_original_payment) do
        create(:payment,
               :govpay,
               govpay_id: govpay_payment_id,
               order: order,
               account: registration.account,
               payment_status: Payment::PAYMENT_STATUS_SUCCESS)
      end

      before do
        webhook_body["resource_id"] = wex_original_payment.govpay_id
        webhook_body["resource"]["payment_id"] = wex_original_payment.govpay_id
      end

      shared_examples "failed refund update" do
        it { expect { run_service }.to raise_error(ArgumentError) }

        it_behaves_like "logs an error"
      end

      context "when the original payment is not found" do
        before { wex_original_payment.destroy! }

        it { expect { run_service }.to raise_error(ArgumentError) }
      end

      context "when the update is not for a refund" do
        before { webhook_body["event_type"] = "card_payment_succeeded" }

        it_behaves_like "failed refund update"
      end

      context "when the update is for a refund" do
        context "when original payment record does not exist" do
          before { wex_original_payment.destroy! }

          it_behaves_like "failed refund update"
        end

        context "when original payment record exists" do
          let(:refunded_amount) { webhook_body.dig("resource", "refund_summary", "amount_submitted").to_i }

          it "creates a new refund payment" do
            expect { run_service }.to change(Payment.where(payment_type: Payment::PAYMENT_TYPE_REFUND), :count).by(1)
          end

          it { expect { run_service }.to change(Payment, :count).by(1) }

          it "creates a refund with correct attributes" do
            run_service
            new_refund = Payment.order(:id).last

            aggregate_failures do
              expect(new_refund.payment_type).to eq Payment::PAYMENT_TYPE_REFUND
              expect(new_refund.payment_amount).to eq 0 - refunded_amount
              expect(new_refund.payment_status).to eq Payment::PAYMENT_STATUS_SUCCESS
              expect(new_refund.account_id).to eq wex_original_payment.account_id
              expect(new_refund.payment_uuid).to be_present
              expect(new_refund.associated_payment).to eq wex_original_payment
              expect(new_refund.refunded_payment_govpay_id).to eq wex_original_payment.govpay_id
            end
          end

          context "when a full refund already exists" do
            before do
              create(:payment,
                     payment_type: Payment::PAYMENT_TYPE_REFUND,
                     payment_status: Payment::PAYMENT_STATUS_SUCCESS,
                     refunded_payment_govpay_id: wex_original_payment.govpay_id,
                     payment_amount: - wex_original_payment.payment_amount)
            end

            it "does not create a refund" do
              expect { run_service }.not_to change(Payment, :count)
            end
          end

          context "when a submitted refund accounts for the refunded amount" do
            let!(:pending_refund) do
              create(:payment,
                     payment_type: Payment::PAYMENT_TYPE_REFUND,
                     payment_status: Payment::PAYMENT_STATUS_SUBMITTED,
                     refunded_payment_govpay_id: wex_original_payment.govpay_id,
                     associated_payment: wex_original_payment,
                     account: registration.account,
                     payment_amount: -refunded_amount)
            end

            it { expect { run_service }.not_to change(Payment, :count) }

            it "updates the submitted refund" do
              run_service

              expect(pending_refund.reload.payment_status).to eq Payment::PAYMENT_STATUS_SUCCESS
            end

            it "counts the refund in the balance" do
              expect { run_service }.to change { registration.reload.account.balance }.by(-refunded_amount)
            end

            context "when the refund was unsuccessful" do
              before { webhook_body["resource"]["state"]["status"] = "error" }

              it "updates the submitted refund to error" do
                run_service

                expect(pending_refund.reload.payment_status).to eq Payment::PAYMENT_STATUS_ERROR
              end
            end

            context "when the webhook status is not one a submitted refund can move to" do
              before { webhook_body["resource"]["state"]["status"] = Payment::PAYMENT_STATUS_CREATED }

              it { expect { run_service }.to raise_error(DefraRubyGovpay::WebhookBaseService::InvalidStatusTransition) }

              it "leaves the refund alone" do
                suppress(StandardError) { run_service }

                expect(pending_refund.reload.payment_status).to eq Payment::PAYMENT_STATUS_SUBMITTED
              end
            end
          end

          context "when the refund has already been confirmed" do
            before do
              create(:payment,
                     payment_type: Payment::PAYMENT_TYPE_REFUND,
                     payment_status: Payment::PAYMENT_STATUS_SUCCESS,
                     refunded_payment_govpay_id: wex_original_payment.govpay_id,
                     associated_payment: wex_original_payment,
                     account: registration.account,
                     payment_amount: -refunded_amount)
            end

            it { expect { run_service }.not_to change(Payment, :count) }
          end

          context "when an unsuccessful refund is recorded against the payment" do
            let(:failed_refund_amount) { refunded_amount }

            before do
              create(:payment,
                     payment_type: Payment::PAYMENT_TYPE_REFUND,
                     payment_status: Payment::PAYMENT_STATUS_ERROR,
                     refunded_payment_govpay_id: wex_original_payment.govpay_id,
                     associated_payment: wex_original_payment,
                     account: registration.account,
                     payment_amount: -failed_refund_amount)
            end

            it "records the refund the webhook reports" do
              expect { run_service }.to change(
                Payment.where(payment_type: Payment::PAYMENT_TYPE_REFUND,
                              payment_status: Payment::PAYMENT_STATUS_SUCCESS), :count
              ).by(1)
            end

            context "when the unsuccessful refund was for part of the payment" do
              let(:failed_refund_amount) { 30 }

              it "records the whole amount the webhook reports" do
                run_service

                expect(Payment.order(:id).last.payment_amount).to eq(-refunded_amount)
              end
            end
          end

          context "when a submitted refund follows an earlier successful one" do
            let(:earlier_refund_amount) { 300 }
            let!(:pending_refund) do
              create(:payment,
                     payment_type: Payment::PAYMENT_TYPE_REFUND,
                     payment_status: Payment::PAYMENT_STATUS_SUBMITTED,
                     refunded_payment_govpay_id: wex_original_payment.govpay_id,
                     associated_payment: wex_original_payment,
                     account: registration.account,
                     payment_amount: -532)
            end

            before do
              create(:payment,
                     payment_type: Payment::PAYMENT_TYPE_REFUND,
                     payment_status: Payment::PAYMENT_STATUS_SUCCESS,
                     refunded_payment_govpay_id: wex_original_payment.govpay_id,
                     associated_payment: wex_original_payment,
                     account: registration.account,
                     payment_amount: -earlier_refund_amount)

              # The webhook amount is cumulative: £3.00 already refunded plus the £5.32 submitted.
              webhook_body["resource"]["refund_summary"]["amount_submitted"] = earlier_refund_amount + 532
            end

            it { expect { run_service }.not_to change(Payment, :count) }

            it "updates the submitted refund" do
              run_service

              expect(pending_refund.reload.payment_status).to eq Payment::PAYMENT_STATUS_SUCCESS
            end
          end

          context "when a partial refund already exists" do
            # The original payment amount is £10.00; here we create a £3.00 pre-existing refund.
            before do
              create(:payment,
                     payment_type: Payment::PAYMENT_TYPE_REFUND,
                     payment_status: Payment::PAYMENT_STATUS_SUCCESS,
                     refunded_payment_govpay_id: wex_original_payment.govpay_id,
                     payment_amount: -300)

              # set up a refund webhook with a total amount refunded of £8.32
              webhook_body["resource"]["refund_summary"]["amount_submitted"] = 832
            end

            it { expect { run_service }.to change(Payment, :count).by(1) }

            it "uses the correct refunded amount" do
              run_service

              # £8.32 total refunded to date minus £3.00 previously refunded
              expect(Payment.order(:id).last.payment_amount).to eq(-532)
            end

            it "has the correct balance" do
              total_charges = registration.account.orders.sum { |o| o.charge_detail&.total_charge_amount }

              run_service

              # Original charge total minus original payment plus (£3.00 + £5.32) total refunded
              expect(registration.reload.account.balance).to eq 0 - total_charges + wex_original_payment.payment_amount - 532
            end
          end

          context "with multiple partial refunds" do
            let(:wex_original_payment) do
              create(:payment,
                     :govpay,
                     payment_amount: 47_600,
                     govpay_id: govpay_payment_id,
                     order: order,
                     account: registration.account,
                     payment_status: Payment::PAYMENT_STATUS_SUCCESS)
            end
            let(:total_charges) { order.charge_detail.total_charge_amount }

            it "multiple refunds" do
              # Note that the refunded amount in the webhook body is cumulative

              aggregate_failures do
                # Refund £10
                webhook_body["resource"]["refund_summary"]["amount_submitted"] = 1_000
                described_class.run(webhook_body)
                expect(wex_original_payment.reload.account.balance).to eq 46_600 - total_charges

                # Refund £50 - the webhook would have a refunded amount of £10 + £50
                webhook_body["resource"]["refund_summary"]["amount_submitted"] = 1_000 + 5_000
                described_class.run(webhook_body)
                expect(wex_original_payment.reload.account.balance).to eq 41_600 - total_charges

                # Refund the remainder
                webhook_body["resource"]["refund_summary"]["amount_submitted"] = 1_000 + 5_000 + 41_600
                described_class.run(webhook_body)
                expect(wex_original_payment.reload.account.balance).to eq(- total_charges)
              end
            end
          end
        end
      end
    end
  end
end
