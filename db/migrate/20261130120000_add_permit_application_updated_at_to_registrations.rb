# frozen_string_literal: true

class AddPermitApplicationUpdatedAtToRegistrations < ActiveRecord::Migration[8.1]
  def change
    add_column :registrations, :permit_application_updated_at, :datetime
  end
end
