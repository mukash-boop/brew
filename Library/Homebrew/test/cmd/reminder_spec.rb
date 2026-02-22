# frozen_string_literal: true

require "cmd/reminder"
require "cmd/shared_examples/args_parse"

RSpec.describe Homebrew::Cmd::Reminder do
  it_behaves_like "parseable arguments"

  it "adds, lists and removes reminders", :integration_test do
    expect { brew "reminder", "add", "Update packages" }
      .to output(/Reminder #1 added: Update packages/).to_stdout
      .and not_to_output.to_stderr
      .and be_a_success
    expect { brew "reminder", "list" }
      .to output(/1\. Update packages/).to_stdout
      .and not_to_output.to_stderr
      .and be_a_success
    expect { brew "reminder", "remove", "1" }
      .to output(/Reminder #1 removed/).to_stdout
      .and not_to_output.to_stderr
      .and be_a_success
  end
end
