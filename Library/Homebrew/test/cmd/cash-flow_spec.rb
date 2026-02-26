# frozen_string_literal: true

require "cmd/cash-flow"
require "cmd/shared_examples/args_parse"

RSpec.describe Homebrew::Cmd::CashFlow do
  it_behaves_like "parseable arguments"

  describe "#run" do
    let(:data_file) { Pathname(Dir.home) / ".brew_cash_flow.json" }

    before { data_file.delete if data_file.exist? }
    after  { data_file.delete if data_file.exist? }

    it "adds an income entry and shows it in the list", :integration_test do
      brew "cash-flow", "add", "income", "1000", "--description=Salary", "--category=work"
      expect { brew "cash-flow", "list" }
        .to output(/income.*1000|1000.*income/i).to_stdout
        .and be_a_success
    end

    it "shows balance in summary after adding income and expense", :integration_test do
      brew "cash-flow", "add", "income", "500"
      brew "cash-flow", "add", "expense", "200"
      expect { brew "cash-flow", "summary" }
        .to output(/Balance.*\+300|Income.*500/im).to_stdout
        .and be_a_success
    end

    it "clears all entries", :integration_test do
      brew "cash-flow", "add", "income", "100"
      brew "cash-flow", "clear"
      expect { brew "cash-flow", "list" }
        .to output(/No entries yet/i).to_stdout
        .and be_a_success
    end

    it "raises an error for unknown subcommand" do
      expect { brew "cash-flow", "unknown" }
        .to be_a_failure
        .and output(/unknown subcommand/i).to_stderr
    end

    it "raises an error for invalid type" do
      expect { brew "cash-flow", "add", "gift", "50" }
        .to be_a_failure
        .and output(/income.*expense/i).to_stderr
    end

    it "raises an error for non-numeric amount" do
      expect { brew "cash-flow", "add", "income", "abc" }
        .to be_a_failure
        .and output(/valid number/i).to_stderr
    end
  end
end
