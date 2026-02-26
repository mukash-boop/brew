# typed: strict
# frozen_string_literal: true

require "abstract_command"
require "json"

module Homebrew
  module Cmd
    class CashFlow < AbstractCommand
      ENTRY_TYPES = T.let(%w[income expense].freeze, T::Array[String])
      private_constant :ENTRY_TYPES

      cmd_args do
        usage_banner "`cash-flow` (`add` <type> <amount> | `list` | `summary` | `clear`)"
        description <<~EOS
          Simple personal cash flow tracker.

          `brew cash-flow add` (`income`|`expense`) <amount> [--description=<desc>] [--category=<cat>]:
          Add an income or expense entry.

          `brew cash-flow list`:
          Show all recorded entries.

          `brew cash-flow summary`:
          Show totals and current balance.

          `brew cash-flow clear`:
          Remove all entries.
        EOS

        flag "--description=",
             description: "Description for the entry."
        flag "--category=",
             description: "Category for the entry (e.g. food, salary, rent)."

        named_args min: 1, max: 3
      end

      sig { override.void }
      def run
        subcommand = args.named.first
        case subcommand
        when "add"     then add_entry
        when "list"    then list_entries
        when "summary" then show_summary
        when "clear"   then clear_entries
        else
          raise UsageError, "unknown subcommand: #{subcommand}"
        end
      end

      private

      sig { returns(Pathname) }
      def data_file
        Pathname(Dir.home) / ".brew_cash_flow.json"
      end

      sig { returns(T::Array[T::Hash[String, T.untyped]]) }
      def load_entries
        return [] unless data_file.exist?

        JSON.parse(data_file.read)
      rescue JSON::ParserError
        []
      end

      sig { params(entries: T::Array[T::Hash[String, T.untyped]]).void }
      def save_entries(entries)
        data_file.write(JSON.pretty_generate(entries))
      end

      sig { void }
      def add_entry
        type = args.named.second
        raise UsageError, "type must be 'income' or 'expense'" unless ENTRY_TYPES.include?(type)

        raw_amount = args.named.third
        raise UsageError, "amount is required" if raw_amount.nil?

        amount = Float(raw_amount)
        raise UsageError, "amount must be positive" unless amount.positive?

        entry = {
          "type"        => type,
          "amount"      => amount,
          "description" => args.description || "",
          "category"    => args.category || "general",
          "date"        => Time.now.strftime("%Y-%m-%d %H:%M"),
        }

        entries = load_entries
        entries << entry
        save_entries(entries)

        sign = type == "income" ? "+" : "-"
        ohai "Added #{type}", "#{sign}#{"%.2f" % amount} | #{entry["category"]} | #{entry["description"]}"
      rescue ArgumentError
        raise UsageError, "amount must be a valid number"
      end

      sig { void }
      def list_entries
        entries = load_entries
        if entries.empty?
          puts "No entries yet. Use `brew cash-flow add income|expense AMOUNT` to add one."
          return
        end

        puts format("%-10s %-8s %10s  %-12s %s", "Date", "Type", "Amount", "Category", "Description")
        puts "-" * 60
        entries.each do |e|
          sign = e["type"] == "income" ? "+" : "-"
          puts format("%-10s %-8s %10s  %-12s %s",
                      e["date"].to_s[0, 10],
                      e["type"],
                      "#{sign}#{"%.2f" % e["amount"]}",
                      e["category"],
                      e["description"])
        end
      end

      sig { void }
      def show_summary
        entries = load_entries
        if entries.empty?
          puts "No entries yet."
          return
        end

        total_income  = entries.select { _1["type"] == "income" }.sum { _1["amount"] }
        total_expense = entries.select { _1["type"] == "expense" }.sum { _1["amount"] }
        balance       = total_income - total_expense

        ohai "Cash Flow Summary"
        puts "  Income:   #{"%.2f" % total_income}"
        puts "  Expenses: #{"%.2f" % total_expense}"
        puts "  #{"=" * 20}"
        balance_sign = balance >= 0 ? "+" : "-"
        puts "  Balance:  #{balance_sign}#{"%.2f" % balance.abs}"
      end

      sig { void }
      def clear_entries
        data_file.delete if data_file.exist?
        puts "All entries cleared."
      end
    end
  end
end
