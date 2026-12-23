# Pasting a setlist stays out of production until the operator switches it on.
# Lists and books made while it was on keep working if it is switched off.
Rails.configuration.x.setlists_enabled =
  ENV.fetch("SETLISTS_ENABLED") { Rails.env.local? }.to_s == "true"
