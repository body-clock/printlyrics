namespace :search_misses do
  desc "Rank missed searches and show why no matches were displayed"
  task report: :environment do
    misses = SearchMiss.recent.limit(Integer(ENV.fetch("LIMIT", 500))).to_a
    if misses.empty?
      puts "No search misses yet."
      next
    end

    groups = misses.group_by { |miss| miss.query.squish.downcase }
    reasons = misses.map(&:reason).tally
    puts "#{misses.size} misses across #{groups.size} queries since #{misses.last.created_at.utc.to_fs(:db)} UTC"
    row = ->(count, label) { puts "#{count.to_s.rjust(5)}  #{label}" }
    puts
    puts "Search outcome"
    row.call(reasons.fetch("no_terms", 0), "No searchable terms")
    row.call(reasons.fetch("no_candidates", 0), "No printable candidates")
    row.call(reasons.fetch("rejected", 0), "Candidates rejected by ranking")
    puts
    rejected = misses.select { |miss| miss.reason == "rejected" }
    first = rejected.count { |miss| miss.attempts.first.fetch("candidates").positive? }
    breakdown = rejected.map(&:rejection_reasons)
    puts "Rejected searches"
    row.call(first, "Candidates on the first attempt")
    row.call(rejected.size - first, "Candidates only on later attempts")
    row.call(breakdown.count(&:empty?), "Rejection details unavailable")
    puts
    puts "Searches by rejection reason (can overlap)"
    breakdown.flatten.tally.sort_by { |key, count| [ -count, key ] }.each do |key, count|
      row.call(count, key.humanize)
    end
    puts
    puts "Search context"
    row.call(misses.count(&:deadline_reached), "Stopped early by deadline")
    row.call(misses.count { |miss| miss.attempts.size == SongQuery::ATTEMPT_LIMIT }, "Reached the attempt limit")
    row.call(misses.count(&:in_songbook), "While adding to a songbook")
    row.call(misses.count { |miss| miss.visit_sheet_count.zero? }, "Before the first sheet of the visit")
    puts
    puts "Search wording"
    misses.map(&:query_shape).tally.sort_by { |shape, count| [ -count, shape ] }.each do |shape, count|
      row.call(count, shape.humanize)
    end
    puts
    puts "Count  Last seen   Latest outcome    Query"
    groups.values.sort_by { |rows| [ -rows.size, -rows.first.id ] }.each do |rows|
      latest = rows.first
      puts "#{rows.size.to_s.rjust(5)}  #{latest.created_at.to_date}  #{latest.reason.ljust(16)}  #{latest.query.to_json}"
    end
  end

  desc "Print individual missed searches with each attempt as JSON Lines, newest first"
  task list: :environment do
    SearchMiss.recent.limit(Integer(ENV.fetch("LIMIT", 50))).each do |miss|
      puts miss.to_json(methods: %i[reason query_shape])
    end
  end
end
