# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
pin "lib/analytics", to: "lib/analytics.js"
pin "lib/settings_store", to: "lib/settings_store.js"
pin "lib/reported_events", to: "lib/reported_events.js"
pin "lib/lyric_layout", to: "lib/lyric_layout.js"
pin "lib/lyric_columns", to: "lib/lyric_columns.js"
pin "lib/songbook_contents", to: "lib/songbook_contents.js"
pin "lib/songbook_update", to: "lib/songbook_update.js"
