require "test_helper"
require "rake"

class SearchMissesRakeTest < ActiveSupport::TestCase
  test "report groups repeats while counting outcomes and deadlines separately" do
    record("Água  Viva")
    record("água viva", candidates: 2, deadline_reached: true)
    record("Another Song")

    output = run_task("search_misses:report")
    assert_outcome_counts(output)
    assert_match(/2\s+\S+\s+rejected\s+"água viva"/, output)
    assert_operator output.index("água viva"), :<, output.index("Another Song")
  end

  test "list preserves each search and the attempts as one JSON object per line" do
    record("Older")
    record("Newer\nquery", candidates: 3)
    rows = run_task("search_misses:list").lines.map { |line| JSON.parse(line) }

    assert_equal [ "Newer\nquery", "Older" ], rows.pluck("query")
    assert_equal "rejected", rows.first["reason"]
    assert_equal 3, rows.first.dig("attempts", 0, "candidates")
  end

  test "report separates older records and counts each rejection reason once per search" do
    record("Older", candidates: 1)
    record_repeated_rejections

    output = run_task("search_misses:report")
    assert_includes output, "1  Candidates on the first attempt"
    assert_includes output, "1  Candidates only on later attempts"
    assert_includes output, "1  Rejection details unavailable"
    assert_includes output, "1  One term short"
    assert_includes output, "1  No overlap"
  end

  test "the existing purge task removes misses only once they reach 180 days" do
    freeze_time do
      old = record("Old", created_at: 180.days.ago)
      recent = record("Recent", created_at: 180.days.ago + 1.second)

      assert_includes run_task("lyrics:purge_expired"), "Deleted 1 expired search miss."
      assert_not SearchMiss.exists?(old.id)
      assert SearchMiss.exists?(recent.id)
    end
  end

  private

  def record(query, candidates: 0, deadline_reached: false, created_at: Time.current)
    SearchMiss.create!(query: query, attempts: [ { kind: "keywords", candidates: candidates } ],
      elapsed_ms: 80, deadline_reached: deadline_reached, in_songbook: false,
      visit_sheet_count: 0, created_at: created_at)
  end

  def run_task(name)
    Rails.application.load_tasks unless Rake::Task.task_defined?(name)
    capture_io { Rake::Task[name].tap(&:reenable).invoke }.first
  end

  def assert_outcome_counts(output)
    assert_includes output, "3 misses across 2 queries"
    assert_includes output, "2  No printable candidates"
    assert_includes output, "1  Candidates rejected by ranking"
    assert_includes output, "1  Stopped early by deadline"
    assert_includes output, "2  Two to five terms"
    assert_includes output, "1  One term" # Search strips the trailing word "Song".
  end

  def record_repeated_rejections
    record("Newer").update!(attempts: [
      { candidates: 0 },
      { candidates: 3, rejections: { one_term_short: 2, no_overlap: 1 } },
      { candidates: 1, rejections: { one_term_short: 1 } }
    ])
  end
end
