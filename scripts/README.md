# Flight Price Monitor

A Ruby script for monitoring flight prices via the [Aviasales/Travelpayouts API](https://travelpayouts.com).

## Setup

1. Register at [travelpayouts.com](https://travelpayouts.com) and get a free API token.
2. Export the token:

```sh
export AVIASALES_TOKEN=your_token_here
```

## Usage

```sh
ruby scripts/flight_price_monitor.rb --from <ORIGIN> --to <DESTINATION> [options]
```

### Options

| Flag | Description | Default |
|------|-------------|---------|
| `--from IATA` | Origin airport IATA code (e.g. `MOW`, `SVO`) | required |
| `--to IATA` | Destination IATA code (e.g. `BKK`, `LED`) | required |
| `--currency C` | Currency: `RUB`, `USD`, `EUR` | `RUB` |
| `--period YYYY-MM` | Month to search | current month |
| `--threshold N` | Alert if price drops below this value | none |

### Examples

```sh
# Moscow → Bangkok, cheapest in March 2026
AVIASALES_TOKEN=abc123 ruby scripts/flight_price_monitor.rb \
  --from MOW --to BKK --period 2026-03

# Moscow → St. Petersburg with a price alert at 3000 ₽
AVIASALES_TOKEN=abc123 PRICE_THRESHOLD=3000 ruby scripts/flight_price_monitor.rb \
  --from MOW --to LED --currency RUB

# Using USD
AVIASALES_TOKEN=abc123 ruby scripts/flight_price_monitor.rb \
  --from MOW --to NYC --currency USD --threshold 400
```

## Automated monitoring (cron)

Run every hour and log output:

```sh
0 * * * * AVIASALES_TOKEN=abc123 ruby /path/to/scripts/flight_price_monitor.rb \
  --from MOW --to BKK --threshold 25000 >> ~/flight_monitor.log 2>&1
```

## Price history

Each run saves a snapshot to `~/.flight_price_monitor/<ORIGIN>_<DESTINATION>.json`.
The script automatically shows:
- Price change since the last check
- All-time lowest price seen
