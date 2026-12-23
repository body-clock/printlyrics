class SetlistSongsController < ApplicationController
  include SongSource

  # A list can hold a hundred lines, each worth several requests to a shared
  # source, and this process has few threads. One lookup runs at a time and the
  # rest are asked to come back, so pasted lists never crowd out everyone else.
  LOOKUPS = Concurrent::Semaphore.new(1)

  rate_limit to: 400, within: 3.minutes
  before_action :find_song
  rescue_from ActiveRecord::RecordNotFound, with: -> { head :not_found }

  def match
    search = look_up_song { return head :accepted }
    SearchMiss.record(search, in_songbook: true, visit_sheet_count: visit.sheet_count) if search && @song.missing?
    render_song
  rescue LrcLibClient::ServiceError => error
    report_source_failure(error)
    head :service_unavailable
  end

  # Each control on a line sends its own answer.
  def update
    answer = params.expect(setlist_song: %i[source_id query lyrics skipped])
    apply_answer(answer)
    render_song
  rescue LrcLibClient::NotFoundError
    render_song(error: t("songs.errors.unavailable"), status: :unprocessable_content)
  rescue LrcLibClient::ServiceError => error
    report_source_failure(error)
    render_song(error: t("songs.errors.load_service"), status: :service_unavailable)
  end

  private

  def look_up_song
    acquired = LOOKUPS.try_acquire(1, 0)
    return yield unless acquired

    @song.find_match!(client: lrc_lib_client)
  ensure
    LOOKUPS.release if acquired
  end

  def apply_answer(answer)
    source_id, query, lyrics = answer.values_at(:source_id, :query, :lyrics)
    return @song.choose!(source_id, client: lrc_lib_client) if source_id.present?
    return @song.reword!(query) if query.present?
    return @song.paste!(lyrics) if lyrics.present?

    @song.skip!(ActiveModel::Type::Boolean.new.cast(answer[:skipped])) if answer.key?(:skipped)
  end

  def find_song
    @setlist = Setlist.find_by!(token: params[:setlist_token])
    @song = @setlist.songs.find(params[:id])
  end

  def song_updates(error)
    [
      turbo_stream.replace(@song, partial: "setlists/song", locals: { song: @song, error: error }),
      turbo_stream.replace("setlist_summary", partial: "setlists/summary", locals: { setlist: @setlist })
    ]
  end

  def render_song(error: nil, status: :ok)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: song_updates(error), status: status }
      format.html { redirect_to @setlist, alert: error, status: :see_other }
    end
  end
end
