namespace :users do
  desc "Create a curator account: bin/rails users:create[you@example.com] " \
       "(password from USERS_PASSWORD env var or an interactive prompt)"
  task :create, [ :email_address ] => :environment do |_task, args|
    email = args[:email_address] or abort "usage: bin/rails users:create[email@example.com]"

    password = ENV["USERS_PASSWORD"] || begin
      require "io/console"
      print "Password (min 10 chars): "
      # chomp, not strip: only drop the Enter newline. strip would silently
      # eat intentional leading/trailing spaces, creating an account whose
      # password differs from what the operator typed.
      $stdin.noecho(&:gets).to_s.chomp.tap { puts }
    end

    user = User.new(email_address: email, password: password, role: "curator")

    if user.save
      puts "Created curator account #{user.email_address}"
    else
      abort user.errors.full_messages.join(", ")
    end
  rescue ActiveRecord::RecordNotUnique
    # The uniqueness validation closes the normal path; this covers the rare
    # check-then-insert race so the operator still gets a readable message
    # instead of a PG backtrace (the DB index is the real guard).
    abort "An account with that email already exists."
  end
end
