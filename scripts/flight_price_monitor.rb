#!/usr/bin/env ruby
# frozen_string_literal: true

# Flight Price Monitor — monitors flight prices via Aviasales/Travelpayouts API.
#
# Usage:
#   ruby scripts/flight_price_monitor.rb [options]
#
# Environment variables:
#   AVIASALES_TOKEN  — your Travelpayouts API token (get at travelpayouts.com)
#   PRICE_THRESHOLD  — alert when price drops below this value (optional)
#
# Examples:
#   AVIASALES_TOKEN=abc123 ruby scripts/flight_price_monitor.rb --from MOW --to LED
#   AVIASALES_TOKEN=abc123 PRICE_THRESHOLD=5000 ruby scripts/flight_price_monitor.rb \
#     --from MOW --to BKK --currency RUB --period 2026-06

require "net/http"
require "json"
require "optparse"
require "time"
require "fileutils"

AVIASALES_API_BASE = "https://api.travelpayouts.com/aviasales"
HISTORY_DIR = File.join(Dir.home, ".flight_price_monitor")

# Fetches cheapest flight prices for a given route and month.
def fetch_prices(token:, origin:, destination:, currency:, period:)
  year, month = period.split("-").map(&:to_i)
  uri = URI("#{AVIASALES_API_BASE}/v3/prices_for_dates")
  uri.query = URI.encode_www_form(
    origin:           origin,
    destination:      destination,
    departure_at:     "#{year}-#{"%.2d" % month}",
    currency:         currency,
    sorting:          "price",
    limit:            10,
    token:            token,
  )

  response = Net::HTTP.get_response(uri)
  raise "API error #{response.code}: #{response.body}" unless response.is_a?(Net::HTTPSuccess)

  data = JSON.parse(response.body)
  raise "API returned error: #{data["error"]}" if data["error"]

  data["data"] || []
end

# Loads price history from disk.
def load_history(origin, destination)
  path = history_path(origin, destination)
  return [] unless File.exist?(path)

  JSON.parse(File.read(path))
rescue JSON::ParserError
  []
end

# Appends a new snapshot to the price history on disk.
def save_history(origin, destination, snapshot)
  FileUtils.mkdir_p(HISTORY_DIR)
  path = history_path(origin, destination)
  history = load_history(origin, destination)
  history << snapshot
  File.write(path, JSON.pretty_generate(history))
end

def history_path(origin, destination)
  File.join(HISTORY_DIR, "#{origin}_#{destination}.json")
end

# Formats a price with the given currency symbol.
def format_price(amount, currency)
  symbols = { "RUB" => "₽", "USD" => "$", "EUR" => "€" }
  sym = symbols.fetch(currency.upcase, currency)
  "#{amount.to_i.to_s.reverse.scan(/\d{1,3}/).join(",").reverse} #{sym}"
end

# Prints the fetched flights in a table.
def print_flights(flights, currency, threshold)
  puts ""
  printf "  %-12s %-8s %-8s %-8s %-16s %-16s\n",
         "Price", "Stops", "Duration", "Airline", "Depart", "Arrive"
  puts "  " + "-" * 72

  flights.each do |f|
    price    = f["price"].to_i
    depart   = Time.parse(f["departure_at"]).strftime("%d %b %H:%M") rescue f["departure_at"]
    arrive   = Time.parse(f["return_at"]).strftime("%d %b %H:%M") rescue "-"
    duration = f["duration_to"] ? "#{f["duration_to"] / 60}h #{f["duration_to"] % 60}m" : "-"
    stops    = f["transfers"].to_i
    airline  = f["airline"].to_s

    alert = threshold && price <= threshold ? " ← LOW PRICE!" : ""
    flag  = stops.zero? ? "[direct]" : "[#{stops} stop#{stops > 1 ? "s" : ""}]"

    printf "  %-12s %-8s %-8s %-8s %-16s %-16s%s\n",
           format_price(price, currency),
           flag,
           duration,
           airline,
           depart,
           arrive,
           alert
  end
end

# Prints a comparison with the previous run's cheapest price.
def print_history_summary(history, currency)
  return if history.size < 2

  prev  = history[-2]
  curr  = history[-1]
  delta = curr["min_price"] - prev["min_price"]
  sign  = delta.positive? ? "+" : ""
  puts ""
  puts "  Change since last check: #{sign}#{format_price(delta, currency)}"
  puts "  All-time low:            #{format_price(history.min_by { |h| h["min_price"] }["min_price"], currency)}"
end

# ── Main ──────────────────────────────────────────────────────────────────────

options = {
  currency:  "RUB",
  period:    Time.now.strftime("%Y-%m"),
  threshold: ENV["PRICE_THRESHOLD"]&.to_i,
}

OptionParser.new do |opts|
  opts.banner = "Usage: ruby scripts/flight_price_monitor.rb [options]"

  opts.on("--from IATA", "Origin airport IATA code (e.g. MOW)") { |v| options[:origin] = v.upcase }
  opts.on("--to IATA",   "Destination IATA code (e.g. LED)")    { |v| options[:destination] = v.upcase }
  opts.on("--currency C","Currency: RUB, USD, EUR (default: RUB)") { |v| options[:currency] = v.upcase }
  opts.on("--period YYYY-MM", "Month to search (default: current month)") { |v| options[:period] = v }
  opts.on("--threshold N", Integer, "Alert threshold price") { |v| options[:threshold] = v }
  opts.on("-h", "--help") { puts opts; exit }
end.parse!

token = ENV["AVIASALES_TOKEN"]
if token.nil? || token.empty?
  warn "Error: AVIASALES_TOKEN environment variable is not set."
  warn "Get your free token at https://travelpayouts.com"
  exit 1
end

%i[origin destination].each do |key|
  next if options[key]

  warn "Error: --#{key == :origin ? "from" : "to"} is required."
  exit 1
end

origin      = options[:origin]
destination = options[:destination]
currency    = options[:currency]
period      = options[:period]
threshold   = options[:threshold]

puts "Flight Price Monitor"
puts "=" * 40
puts "Route:     #{origin} → #{destination}"
puts "Period:    #{period}"
puts "Currency:  #{currency}"
puts "Threshold: #{threshold ? format_price(threshold, currency) : "none"}"
puts "Checked:   #{Time.now.strftime("%Y-%m-%d %H:%M:%S")}"

begin
  flights = fetch_prices(
    token:       token,
    origin:      origin,
    destination: destination,
    currency:    currency,
    period:      period,
  )
rescue => e
  warn "Failed to fetch prices: #{e.message}"
  exit 1
end

if flights.empty?
  puts "\nNo flights found for #{origin} → #{destination} in #{period}."
  exit 0
end

min_price = flights.min_by { |f| f["price"].to_i }["price"].to_i

snapshot = {
  "checked_at" => Time.now.iso8601,
  "min_price"  => min_price,
  "period"     => period,
}

history = load_history(origin, destination)
save_history(origin, destination, snapshot)

puts "\nFound #{flights.size} flights. Cheapest: #{format_price(min_price, currency)}"
print_flights(flights, currency, threshold)
print_history_summary(history, currency)

if threshold && min_price <= threshold
  puts ""
  puts "*** PRICE ALERT: #{format_price(min_price, currency)} is at or below your threshold of #{format_price(threshold, currency)}! ***"
end

puts ""
