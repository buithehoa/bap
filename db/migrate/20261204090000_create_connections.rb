class CreateConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :connections do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :provider, null: false
      t.string :uid, null: false
      t.text :access_token, null: false
      t.text :refresh_token, null: false
      t.datetime :expires_at, null: false
      t.string :scope
      t.timestamps
    end
    # One connection per service per user, and one Bap user per service account.
    add_index :connections, [ :user_id, :provider ], unique: true
    add_index :connections, [ :provider, :uid ], unique: true
  end
end
