module LyricSearch
  extend ActiveSupport::Concern

  included do
    # Tests inject a fake source client through this seam.
    class_attribute :lrc_lib_client_factory, default: -> { LrcLibClient.new }
  end

  def search
    search = prepare_search
    return render_search_results(search) if search.perform(client: lrc_lib_client)

    @search_error = search.errors.first&.message
    render :new, status: :unprocessable_content
  rescue LrcLibClient::ServiceError => error
    report_source_failure(error)
    @search_error = t("songs.errors.service")
    render :new, status: :service_unavailable
  end

  def select
    set_search_context
    load_selection
    render :new, status: :ok
  rescue LrcLibClient::NotFoundError
    render_select_error(t("songs.errors.unavailable"), :unprocessable_content)
  rescue LrcLibClient::ServiceError => error
    # The search itself answered; only the lyrics lookup failed. Saying the
    # search is down here is both wrong and what hides a recovered search behind
    # a message the visitor reads as an outage.
    report_source_failure(error)
    render_select_error(t("songs.errors.load_service"), :service_unavailable, retry_result_id: params[:result_id])
  end

  private

  def set_search_context
    @query = params[:query].to_s.strip
    @songbook = songbook_context
  end

  def prepare_search
    set_search_context
    @lyric = Lyric.new
    # Going back to a list the visitor has already seen is not another search.
    @reopened = params[:reopened].present?
    SongSearch.new(query: @query)
  end

  def render_search_results(search)
    @results = search.results
    if search.empty?
      prepare_manual_entry(search)
    else
      @search_status = t("lyrics.search.status", count: @results.size)
    end
    render :new, status: :ok
  end

  def prepare_manual_entry(search)
    SearchMiss.record(search, in_songbook: @songbook.present?, visit_sheet_count: visit.sheet_count) unless @reopened

    # A missed search still gives the manual form a title.
    @lyric = Lyric.new(title: @query)
    @retry_title = search.retry_title
    @close_matches = search.close_matches
    @search_status = t(@close_matches.any? ? "lyrics.search.close" : "lyrics.search.empty")
  end

  def load_selection
    lookup = SongLookup.new
    lookup.perform(params[:result_id], client: lrc_lib_client)
    @lyric = lookup.lyric
    @loaded_status = t("lyrics.status.loaded")
    @catalog_token = lookup.catalog_token
  end

  def lrc_lib_client
    @lrc_lib_client ||= self.class.lrc_lib_client_factory.call
  end

  def render_select_error(message, status, retry_result_id: nil)
    @lyric = Lyric.new(title: @query)
    @catalog_token = nil
    @search_error = message
    @retry_result_id = retry_result_id

    render :new, status: status
  end

  # A source failure is handled copy for the visitor, and an outage the source
  # owns is not a defect in this app: it becomes an Insights event, so a busy
  # or hung LRCLIB is visible without opening a fault nobody can act on. A
  # failure the client did not anticipate still opens one. Honeybadger receives
  # the endpoint, status, and the source's own explanation; the visitor's query
  # never leaves this method.
  def report_source_failure(error)
    Rails.logger.warn("LRCLIB unavailable during lyrics##{action_name}: #{error.message}")
    detail = failure_details(error)
    if error.source_unavailable?
      Honeybadger.event("lrclib_source_failure", detail)
    else
      Honeybadger.notify(error, context: detail)
    end
  end

  def failure_details(error)
    {
      action: action_name,
      endpoint: error.endpoint,
      status: error.status,
      attempts: error.attempts,
      detail: error.detail
    }.compact
  end
end
