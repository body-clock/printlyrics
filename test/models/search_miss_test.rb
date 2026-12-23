require "test_helper"

class SearchMissTest < ActiveSupport::TestCase
  test "links and email addresses are redacted even from the alternative requests" do
    search = empty_search("Mélodie https://example.org/private someone@example.com /lyrics/secret")
    miss = SearchMiss.record(search, in_songbook: false, visit_sheet_count: 0).reload

    assert_equal "Mélodie [redacted] [redacted] [redacted]", miss.query
    assert_equal "redacted", miss.query_shape
    assert_equal search.attempts.size, miss.attempts.size
    assert_equal "no_candidates", miss.reason
    assert_no_match(/private|someone|example|secret/, miss.to_json)
  end

  test "a valid query with no searchable terms still records a miss" do
    search = empty_search("https://example.org/private")
    miss = SearchMiss.record(search, in_songbook: false, visit_sheet_count: 0)

    assert_equal "no_terms", miss.reason
    assert_empty miss.attempts
  end

  test "a storage error does not break search or log the submitted words" do
    search = empty_search("Something secret")
    output = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(output)

    unavailable_store.record(search, in_songbook: false, visit_sheet_count: 0)

    assert_includes output.string, "ActiveRecord::StatementInvalid"
    assert_not_includes output.string, search.query
  ensure
    Rails.logger = original
  end

  private

  def empty_search(query)
    client = Object.new
    client.define_singleton_method(:search) { |*, **| [] }
    search = SongSearch.new(query: query)
    assert search.perform(client: client)
    assert search.empty?
    search
  end

  def unavailable_store
    Class.new(SearchMiss) do
      def self.create!(**attributes)
        raise ActiveRecord::StatementInvalid, attributes.fetch(:query)
      end
    end
  end
end
