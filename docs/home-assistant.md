# Home Assistant

Nook runs Home Assistant from [server.nix](../modules/services/home-assistant/server.nix).
Integrations that need a config entry still need their Python dependencies in
`extraComponents`, because Home Assistant runs with `--skip-pip`.

## Google Nest

The bedroom thermostat comes in through Google's Smart Device Management API
(the `nest` component). Home Assistant no longer reads Nest credentials from YAML,
so the config entry and OAuth tokens live in `/var/lib/hass/.storage` on Nook.
These are the identifiers it was set up with on 2026-12-08:

| Piece | Value |
| --- | --- |
| Google Cloud project | `home-ass-f6ffe` (Smart Device Management and Cloud Pub/Sub APIs enabled) |
| OAuth client | `ha`, `58647514377-g2jh3j27guujguvmoqttiqbh0s6uldjf.apps.googleusercontent.com`, redirect `https://my.home-assistant.io/redirect/oauth` |
| Device Access project | `home-assistent`, `82961d5f-203b-4a71-bee6-3e90432e48e1` |
| Pub/Sub topic | `projects/home-ass-f6ffe/topics/home-assistant-SkK4Qw0wAe` (created by Home Assistant, enabled in Device Access) |
| Entities | `climate.bedroom_thermostat`, `sensor.bedroom_thermostat_{temperature,humidity}` (device renamed to Bedroom Thermostat and placed in the Bedroom area in Home Assistant; Google Home still calls its room Dining Room) |

Home Assistant holds the client secret as an application credential. The
Cloud console no longer shows existing secrets; to set the integration up again,
add a new secret to the `ha` client, then add Google Nest under
**Settings → Devices & services** and enter the two project IDs above. The flow
offers the existing Pub/Sub topic and creates its own subscription.

The OAuth app is unverified, so Google shows an "unverified app"
warning during consent.
