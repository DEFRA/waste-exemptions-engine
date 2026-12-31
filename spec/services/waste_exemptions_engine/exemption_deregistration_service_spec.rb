# frozen_string_literal: true

require "rails_helper"

module WasteExemptionsEngine
  RSpec.describe ExemptionDeregistrationService do
    describe "run" do
      let(:transient_registration) { create(:renewing_registration) }
      let(:registration) { transient_registration.registration }
      let(:deregistration_confirmation_email_service) { instance_double(DeregistrationConfirmationEmailService) }
      let(:registration_edit_confirmation_email_service) { instance_double(RegistrationEditConfirmationEmailService) }

      subject(:run_service) { described_class.run(transient_registration) }

      before do
        allow(DeregistrationConfirmationEmailService).to receive(:new).and_return(deregistration_confirmation_email_service)
        allow(deregistration_confirmation_email_service).to receive(:run)
        allow(RegistrationEditConfirmationEmailService).to receive(:new).and_return(registration_edit_confirmation_email_service)
        allow(registration_edit_confirmation_email_service).to receive(:run)
      end

      shared_examples "records the deregistration in the registration version" do
        let(:version) { registration.versions.reorder(:id).last }
        let(:version_json) { JSON.parse(version.json) }

        before { registration.update_columns(reason_for_change: "An older reason", updated_at: 1.week.ago) }

        it "saves the ceased exemptions" do
          run_service
          ceased = version_json["registration_exemptions"].select { |re| re["state"] == "ceased" }
          expect(ceased.pluck("exemption_id")).to match_array(removed_exemption_ids)
        end

        it "saves the reason for change" do
          run_service
          expect(version_json["reason_for_change"]).to eq(I18n.t("self_serve_deregistration.message"))
        end

        it "is dated at the time of the deregistration" do
          run_service
          expect(version.created_at).to be_within(1.minute).of(Time.zone.now)
        end
      end

      context "with no changes" do
        it "does not modify the registration" do
          expect { run_service }.not_to change(transient_registration, :updated_at)
        end

        it "does not send a deregistration confirmation email" do
          run_service
          expect(deregistration_confirmation_email_service).not_to have_received(:run)
        end

        it "does not send a registration edit confirmation email" do
          run_service
          expect(registration_edit_confirmation_email_service).not_to have_received(:run)
        end

        it "returns false" do
          expect(run_service).to be false
        end
      end

      context "with all exemptions removed" do
        let(:removed_exemption_ids) { registration.registration_exemptions.pluck(:exemption_id) }

        before do
          transient_registration.exemptions = []
          transient_registration.save!
        end

        # the registration does not have a status of its own; status is at the registration_exemption level
        it "deactivates all exemptions for the registration" do
          expect { run_service }.to change { registration.registration_exemptions.pluck(:state).uniq }
            .from(["active"])
            .to(["ceased"])
        end

        it "sets the deregistered_at timestamp for all exemptions" do
          expect { run_service }.to change { registration.registration_exemptions.pluck(:deregistered_at).uniq }
            .from([nil])
            .to([Date.today])
        end

        it "sets the self-serve deregistration message for each registration_exemption" do
          expect { run_service }.to change { registration.registration_exemptions.pluck(:deregistration_message).uniq }
            .from([nil])
            .to([I18n.t("self_serve_deregistration.message")])
        end

        it "sets deregistered_by for each registration_exemption" do
          registration.update_column(:edit_link_requested_by, "test@example.com")
          expect { run_service }.to change { registration.registration_exemptions.pluck(:deregistered_by).uniq }
            .from([nil])
            .to(["test@example.com"])
        end

        with_versioning do
          it_behaves_like "records the deregistration in the registration version"

          it "creates a new registration version" do
            expect { run_service }.to change { registration.versions.count }.by(1)
          end

          it "sets whodunnit for registration version" do
            registration.edit_link_requested_by = "test@example.com"
            run_service
            expect(registration.versions.last.whodunnit).to eq("test@example.com")
          end

          it "creates a new registration exemption version" do
            expect { run_service }.to change { registration.registration_exemptions.order(:id).first.versions.count }.by(1)
          end

          it "sets whodunnit for registration exemption version" do
            registration.edit_link_requested_by = "test@example.com"
            run_service
            expect(registration.registration_exemptions.order(:id).first.versions.last.whodunnit).to eq("test@example.com")
          end
        end

        it "sends a confirmation email" do
          run_service
          expect(deregistration_confirmation_email_service).to have_received(:run)
        end

        it "returns true" do
          expect(run_service).to be true
        end
      end

      context "with a subset of exemptions removed" do
        let(:removed_exemption_ids) { [registration.registration_exemptions.order(:id).first.exemption_id, registration.registration_exemptions.order(:id).last.exemption_id] }

        before do
          transient_registration.exemptions = transient_registration.exemptions.reject do |tre|
            removed_exemption_ids.include?(tre.id)
          end
          transient_registration.save!
        end

        it "removes the exemptions" do
          expect { run_service }.to change { registration.registration_exemptions.where(state: "ceased").count }
            .from(0)
            .to(removed_exemption_ids.length)
        end

        it "deactivates the removed exemptions" do
          expect { run_service }.to change { removed_registration_exemptions.pluck(:state).uniq }
            .to(["ceased"])
        end

        it "sets the deregistered_at timestamp each removed exemption" do
          expect { run_service }.to change { removed_registration_exemptions.pluck(:deregistered_at).uniq }
            .to([Date.today])
        end

        it "sets the self-serve deregistration message for each removed exemption" do
          expect { run_service }.to change { removed_registration_exemptions.pluck(:deregistration_message).uniq }
            .to([I18n.t("self_serve_deregistration.message")])
        end

        it "sets deregistered_by for each removed exemption" do
          registration.update_column(:edit_link_requested_by, "test@example.com")
          expect { run_service }.to change { removed_registration_exemptions.pluck(:deregistered_by).uniq }
            .to(["test@example.com"])
        end

        it "does not modify the remaining exemptions" do
          expect { run_service }.not_to change { (registration.exemptions - removed_registration_exemptions).pluck(:updated_at) }
        end

        with_versioning do
          it_behaves_like "records the deregistration in the registration version"

          it "creates a new registration version" do
            expect { run_service }.to change { registration.versions.count }.by(1)
          end

          it "creates a new registration exemption version" do
            expect { run_service }.to change { registration.registration_exemptions.order(:id).first.versions.count }.by(1)
          end
        end

        it "sends a confirmation email" do
          run_service
          expect(registration_edit_confirmation_email_service).to have_received(:run)
        end

        it "returns true" do
          expect(run_service).to be true
        end
      end

      def removed_registration_exemptions
        registration.reload.registration_exemptions.select { |ex| removed_exemption_ids.include?(ex.exemption_id) }
      end
    end
  end
end
