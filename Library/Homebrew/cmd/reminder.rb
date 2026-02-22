# typed: strict
# frozen_string_literal: true

require "abstract_command"
require "json"
require "time"

module Homebrew
  module Cmd
    class Reminder < AbstractCommand
      cmd_args do
        usage_banner "`reminder` (`add` <message>|`list`|`remove` <id>)"
        description <<~EOS
          Manage brew reminders.

          If no subcommand is given, list all reminders.
        EOS
        named_args min: 0
      end

      sig { override.void }
      def run
        subcommand = args.named.first
        case subcommand
        when "add"
          message = args.named.drop(1).join(" ")
          odie "Please provide a reminder message." if message.blank?
          add_reminder(message)
        when "remove", "rm"
          id_str = args.named[1]
          odie "Please provide a reminder ID." if id_str.nil?
          remove_reminder(Integer(id_str))
        when "list", nil
          list_reminders
        else
          odie "Unknown subcommand: #{subcommand}"
        end
      end

      private

      sig { returns(Pathname) }
      def reminders_file
        Pathname.new(Dir.home) / ".brew_reminders.json"
      end

      sig { returns(T::Array[T.untyped]) }
      def load_reminders
        return [] unless reminders_file.exist?

        parsed = JSON.parse(reminders_file.read)
        parsed.is_a?(Array) ? parsed : []
      rescue JSON::ParserError
        []
      end

      sig { params(data: T::Array[T.untyped]).void }
      def save_reminders(data)
        reminders_file.write(JSON.pretty_generate(data))
      end

      sig { params(message: String).void }
      def add_reminder(message)
        data = load_reminders
        ids = data.filter_map { |r| r["id"] if r["id"].is_a?(Integer) }
        id = (ids.max || 0) + 1
        data << { "id" => id, "message" => message, "created_at" => Time.now.iso8601 }
        save_reminders(data)
        ohai "Reminder ##{id} added: #{message}"
      end

      sig { params(id: Integer).void }
      def remove_reminder(id)
        data = load_reminders
        original_count = data.size
        data.reject! { |r| r["id"] == id }
        odie "Reminder ##{id} not found." if data.size == original_count

        save_reminders(data)
        ohai "Reminder ##{id} removed."
      end

      sig { void }
      def list_reminders
        data = load_reminders
        if data.empty?
          opoo "No reminders found. Add one with: brew reminder add <message>"
          return
        end

        data.each do |r|
          puts "#{r["id"]}. #{r["message"]} (added: #{r["created_at"]})"
        end
      end
    end
  end
end
