class CreateWeatherTables < ActiveRecord::Migration[8.1]
  def change
    create_table :invites do |t|
      t.string :code, null: false, index: { unique: true }
      t.string :label
      t.integer :max_uses, null: false, default: 1
      t.integer :uses, null: false, default: 0
      t.datetime :expires_at
      t.timestamps
    end

    create_table :devices do |t|
      t.references :invite, foreign_key: { on_delete: :nullify }
      t.string :token_digest, null: false, index: { unique: true }
      t.string :platform, null: false
      t.string :name
      t.string :push_token, index: { unique: true }
      t.datetime :last_seen_at
      t.timestamps
    end

    create_table :places do |t|
      t.references :device, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.decimal :lat, precision: 7, scale: 3, null: false
      t.decimal :lon, precision: 7, scale: 3, null: false
      t.boolean :alerts_enabled, null: false, default: true
      t.string :min_severity, null: false, default: "Moderate"
      t.datetime :alerts_checked_at
      t.timestamps
      t.index %i[lat lon]
    end

    create_table :alert_deliveries do |t|
      t.references :place, null: false, foreign_key: { on_delete: :cascade }
      t.string :alert_id, null: false
      t.string :event, null: false
      t.integer :rank, null: false
      t.string :status, null: false, default: "pending"
      t.string :title, null: false
      t.text :body
      t.string :severity
      t.datetime :expires_at
      t.datetime :sent_at
      t.string :error
      t.timestamps
      t.index %i[place_id alert_id], unique: true
    end

    create_table :cached_responses do |t|
      t.string :url, null: false, index: { unique: true }
      t.jsonb :body, null: false
      t.datetime :fetched_at, null: false
    end

    create_table :heartbeats do |t|
      t.string :name, null: false, index: { unique: true }
      t.datetime :last_run_at
      t.datetime :last_success_at
      t.string :last_error
    end
  end
end
