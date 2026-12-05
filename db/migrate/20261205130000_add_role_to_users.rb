class AddRoleToUsers < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :role, :string, null: false, default: "learner"
    # Everyone who had an account before roles existed was a curator: signing
    # up was closed, and the only accounts were the ones editing the deck.
    execute "UPDATE users SET role = 'curator'"
    add_check_constraint :users, "role IN ('learner', 'curator')", name: "users_role_check"
    add_index :users, :role
  end

  def down
    remove_index :users, :role
    remove_check_constraint :users, name: "users_role_check"
    remove_column :users, :role
  end
end
