class CreateContributions < ActiveRecord::Migration[8.1]
  def change
    create_table :contributions do |t|
      t.string :repo, null: false
      t.integer :number, null: false
      t.string :title, null: false
      t.string :url, null: false
      t.string :state, null: false, default: "open"
      t.datetime :opened_at
      t.datetime :merged_at
      t.boolean :hidden, null: false, default: false
      t.integer :repo_stars, null: false, default: 0
      t.timestamps
    end
    add_index :contributions, [ :repo, :number ], unique: true
  end
end
