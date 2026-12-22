# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe RegistrationCompletionService do
    let(:new_charged_registration) { create(:new_charged_registration, :complete, workflow_state: "registration_complete_form") }
    let(:new_registration) { new_charged_registration }
    let(:registration) { Registration.order(:id).last }

    describe "#complete" do

      subject(:run_service) { described_class.run(transient_registration: new_registration) }

      it "is idempotent" do
        run_service
        run_service

        expect(WasteExemptionsEngine::Registration.count).to eq(1)
      end

      context "when a race condition calls the service twice" do
        it { expect(ActiveRecord::Base.connection.pool.size).to be > 3 }

        it "generates only one record and fails to execute subsequent calls" do
          should_wait = true
          concurrency_level = 4

          begin
            threads = Array.new(concurrency_level) do
              Thread.new do
                while should_wait
                  # Do nothing, just wait
                end

                begin
                  run_service
                rescue StandardError
                  Rails.logger.info "Expected spec exception"
                end
              end
            end
          ensure
            ActiveRecord::Base.connection_pool.disconnect!
          end

          should_wait = false
          threads.each(&:join)

          expect(WasteExemptionsEngine::Registration.count).to eq(1)

          # Clean up after the threads have executed
          WasteExemptionsEngine::Account.delete_all
          WasteExemptionsEngine::Address.delete_all
          WasteExemptionsEngine::Person.delete_all
          WasteExemptionsEngine::RegistrationExemption.delete_all
          WasteExemptionsEngine::Registration.delete_all
        end
      end

      context "when the registration can be completed" do
        before do
          allow(ConfirmationEmailService).to receive(:run)
          allow(NotifyConfirmationLetterService).to receive(:run)
          allow(RegistrationPendingBankTransferLetterService).to receive(:run)
          allow(RegistrationPendingBankTransferEmailService).to receive(:run)
          allow(ProofOfPaymentService).to receive(:run)
        end

        it "copies attributes from the new_registration to the registration" do
          new_registration_attribute = new_registration.operator_name
          run_service
          registration_attribute = registration.operator_name
          expect(registration_attribute).to eq(new_registration_attribute)
        end

        it "copies attributes from associated transient objects to non-transient objects" do
          new_registration_attribute = new_registration.site_address.description
          run_service
          registration_attribute = registration.site_address.description
          expect(registration_attribute).to eq(new_registration_attribute)
        end

        it "assigns sequential site_suffix to site addresses" do
          run_service

          expect(registration.site_address.site_suffix).to eq("00001")
        end

        context "when there are multiple site addresses" do
          let(:new_charged_registration) do
            create(:new_charged_registration, :complete, workflow_state: "registration_complete_form").tap do |reg|
              reg.update(is_multisite_registration: true)
              create(:transient_address, :site_address, transient_registration: reg)
              create(:transient_address, :site_address, transient_registration: reg)
            end
          end

          it "assigns sequential site_suffixes based on creation order" do
            run_service

            site_addresses = registration.site_addresses.order(:id)
            expect(site_addresses.map(&:site_suffix)).to eq(%w[00001 00002 00003])
          end
        end

        it "sets the correct value for submitted_at" do
          run_service
          expect(registration.submitted_at).to eq(Date.current)
        end

        context "when the transient registration's assistance mode is set" do
          before do
            allow(new_registration).to receive(:assistance_mode).and_return("foo")
          end

          it "sets the registration's assistance mode to the same value" do
            run_service
            expect(registration.reload.assistance_mode).to eq("foo")
          end
        end

        context "when the transient registration's assistance mode is not set" do
          before do
            allow(new_registration).to receive(:assistance_mode).and_return(nil)
          end

          it "sets the registration's assistance mode to nil" do
            run_service
            expect(registration.reload.assistance_mode).to be_nil
          end
        end

        it "deletes the new_registration" do
          run_service
          expect(NewChargedRegistration.where(reference: new_registration.reference).count).to eq(0)
        end

        context "when the contact email is present" do
          context "when payment method is not bank transfer" do
            it "sends a confirmation email to the contact email" do
              run_service

              expect(ConfirmationEmailService).to have_received(:run).with(registration: instance_of(Registration),
                                                                           recipient: new_registration.contact_email)
            end
          end

          context "when payment method is bank transfer" do
            before do
              allow(RegistrationPendingBankTransferEmailService).to receive(:run)
            end

            it "sends a registration pending bank transfer payment email to the contact email" do
              new_registration.update(temp_payment_method: Payment::PAYMENT_TYPE_BANK_TRANSFER)

              run_service

              expect(RegistrationPendingBankTransferEmailService).to have_received(:run).with(registration: instance_of(Registration),
                                                                                              recipient: new_registration.contact_email)
            end
          end

          it "does not send a confirmation letter" do
            run_service

            expect(NotifyConfirmationLetterService).not_to have_received(:run)
          end
        end

        context "when payment was made by card" do
          it "sends proof of payment" do
            run_service

            expect(ProofOfPaymentService).to have_received(:run).with(registration: instance_of(Registration))
          end

          it "activates the registration from today" do
            new_registration.update(exemptions: create_list(:exemption, 2))

            run_service

            expect(registration.registration_exemptions).to be_present.and all(
              have_attributes(state: "active", registered_on: Date.current, expires_on: be_present)
            )
          end
        end

        context "when payment will be made by bank transfer" do
          before do
            new_registration.update(temp_payment_method: Payment::PAYMENT_TYPE_BANK_TRANSFER)
          end

          it "does not send proof of payment before payment is received" do
            run_service

            expect(ProofOfPaymentService).not_to have_received(:run)
          end
        end

        context "when a charged registration will be paid by bank transfer" do
          let(:new_charged_registration) do
            create(:new_charged_registration, :complete,
                   exemptions: create_list(:exemption, 2),
                   temp_payment_method: Payment::PAYMENT_TYPE_BANK_TRANSFER)
          end

          before { new_charged_registration.update(order: create(:order, :with_charge_detail)) }

          it "leaves the registration pending without dates" do
            run_service

            expect(registration.registration_exemptions).to be_present.and all(
              have_attributes(state: "pending", registered_on: nil, expires_on: nil)
            )
          end

          context "with multiple sites" do
            before { create(:transient_address, :site_address, transient_registration: new_charged_registration) }

            it "leaves the exemptions pending at every site" do
              run_service

              aggregate_failures do
                expect(registration.site_addresses.count).to eq(2)
                expect(registration.site_addresses.flat_map(&:registration_exemptions).map(&:state).uniq).to eq(["pending"])
              end
            end
          end
        end

        context "when the contact email is blank" do
          let(:new_charged_registration) { create(:new_charged_registration, :complete, :has_no_email) }

          context "when payment method is not bank transfer" do
            it "sends a confirmation letter" do
              run_service

              expect(NotifyConfirmationLetterService).to have_received(:run).with(registration: instance_of(Registration)).once
            end

            it "does not send any confirmation emails" do
              run_service

              expect(ConfirmationEmailService).not_to have_received(:run)
            end
          end

          context "when payment method is bank transfer" do
            before do
              new_registration.update(temp_payment_method: Payment::PAYMENT_TYPE_BANK_TRANSFER)
            end

            it "sends a bank transfer letter" do
              run_service

              expect(RegistrationPendingBankTransferLetterService).to have_received(:run).with(registration: instance_of(Registration)).once
            end

            it "does not send a confirmation letter" do
              run_service

              expect(NotifyConfirmationLetterService).not_to have_received(:run)
            end

            it "does not send any confirmation emails" do
              run_service

              expect(ConfirmationEmailService).not_to have_received(:run)
            end
          end
        end

        context "when the transient registration is a renewal" do
          let(:renewing_registration) { create(:renewing_registration) }

          it "copies over data about the referring registration" do
            referring_registration = renewing_registration.referring_registration

            new_registration = described_class.run(transient_registration: renewing_registration)

            aggregate_failures do
              expect(new_registration.referring_registration).to eq(referring_registration)
              expect(referring_registration.referred_registration).to eq(new_registration)
            end
          end
        end

        context "when the transient_registration has people" do
          context "when the organisation is a partnership" do
            let(:new_charged_registration) { create(:new_charged_registration, :complete, :has_people, :partnership) }

            it "copies the people" do
              people_count = new_registration.people.count

              registration = described_class.run(transient_registration: new_registration)

              expect(registration.people.count).to eq(people_count)
            end
          end

          context "when the organisation is not a partnership" do
            let(:new_charged_registration) { create(:new_charged_registration, :complete, :has_people, :sole_trader) }

            it "does not copy the people" do
              registration = described_class.run(transient_registration: new_registration)

              expect(registration.people.count).to eq(0)
            end
          end
        end

        context "when the transient_registration has a company_no" do
          context "when the organisation type uses a company_no" do
            let(:new_charged_registration) { create(:new_charged_registration, :complete, :has_company_no, :limited_company) }

            it "copies the company_no" do
              company_no = new_registration.company_no

              registration = described_class.run(transient_registration: new_registration)

              expect(registration.company_no).to eq(company_no)
            end
          end

          context "when the organisation type does not use a company_no" do
            let(:new_charged_registration) { create(:new_charged_registration, :complete, :has_company_no, :sole_trader) }

            it "does not copy the company_no" do
              registration = described_class.run(transient_registration: new_registration)

              expect(registration.company_no).to be_nil
            end
          end
        end

        context "when the transient_registration is charged" do
          let(:order) { create(:order, :with_charge_detail, order_owner: new_charged_registration) }
          let(:placeholder_registration) { create(:registration, placeholder: true, account: build(:account)) }
          let(:new_charged_registration) do
            create(:new_charged_registration, :complete,
                   reference: placeholder_registration.reference,
                   workflow_state: "registration_complete_form")
          end

          before do
            new_charged_registration.update(order: order)
            placeholder_registration.account.payments << create(:payment, payment_amount: order.total_charge_amount, payment_status: "success")
          end

          subject(:run_service) { described_class.run(transient_registration: new_charged_registration) }

          it "copies over charging attributes" do
            registration = run_service

            expect(registration.charged).to be_truthy
          end

          it "does not create a new registration" do
            expect { run_service }.not_to change(Registration, :count)
          end

          it "does not create a new account for the registration" do
            expect { run_service }.not_to change(Account, :count)
          end

          it "copies the order to the account" do
            registration = run_service

            expect(registration.account.orders).to include(order)
          end

          it "sets the account balance to 0" do
            registration = run_service

            expect(registration.account.balance).to eq(0)
          end

          it "sets the registration placeholder attribute to false" do
            expect { run_service }.to change { registration.reload.placeholder }.to false
          end
        end
      end
    end
  end
end
