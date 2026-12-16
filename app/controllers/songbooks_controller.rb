class SongbooksController < ApplicationController
  rescue_from ActiveRecord::RecordNotFound, with: :songbook_not_found

  def create
    lyrics = requested_lyrics
    return songbook_not_found if lyrics.empty?

    songbook = Songbook.start_with(*lyrics, layout: requested_layout)

    # Accepting the offer is an answer to it, the same as declining. The visit
    # must not be offered the same set on the next page it renders.
    visit.answer_offer! if params[:lyric_tokens].present?

    # This action gathers sheets the visitor already made, so a set that is
    # already complete here came from the offer. Continuing to add a song starts
    # a one-song draft instead, and only becomes a set later.
    remember_created_songbook(songbook, origin: "offer")

    # Starting a songbook from a sheet goes straight to the entry form
    # for the next song. Anything else — including
    # the offer that gathers sheets a visitor already made — wants the set it
    # just created. Only this one value is honoured, so the parameter cannot
    # send anyone anywhere else.
    if params[:then] == "add_song" && !songbook.full?
      redirect_to root_path(songbook: songbook.token)
    else
      redirect_to songbook
    end
  end

  def show
    @songbook = Songbook.preload(entries: :lyric).renew_retention!(params[:token])
    @upgrade_available = SongbookCheckout.available_for?(@songbook)
    session[:songbook_buyer] ||= SecureRandom.hex(24) if @upgrade_available
    @generated_page_key = generated_page_key
    @created_songbook = created_songbook
    # A song added to a set lands here rather than on its own page, and the
    # visit made that sheet like any other.
    remember_visit_sheet(@generated_page_key)

    @account_prompt = account_prompt_for?(songbook_made_by_visit?)
  end

  # The control bar above the set changes every song at once. A visitor who
  # wants one format for the whole book should not have to repeat it per song.
  def update
    @songbook = Songbook.active.find_by!(token: params[:token])
    layout = requested_layout(require_all: false)
    return render_layout_error unless layout

    @songbook.entries.update_all(layout.merge(updated_at: Time.current))
    head :no_content
  end

  # A song's own controls change that song alone. The set keeps one layout per
  # entry, so a two-column chorus and a one-column verse can sit in one book.
  def update_song
    @songbook = Songbook.active.find_by!(token: params[:token])
    entry = @songbook.entries.joins(:lyric)
      .find_by!(lyrics: { token: params[:lyric_token] })
    layout = requested_layout
    return render_layout_error unless layout

    entry.update!(layout)
    head :no_content
  end

  def swap
    songbook = Songbook.active.find_by!(token: params[:token])
    swapped = songbook.swap_neighbors!(params.expect(:first_token), params.expect(:second_token))
    head swapped ? :no_content : :conflict
  end

  def destroy_song
    @songbook = Songbook.active.find_by!(token: params[:token])
    @songbook.remove!(Lyric.find_by!(token: params[:lyric_token]))

    redirect_to @songbook
  end

  private

  # The preview controls are presentational, but their values are persisted so
  # the book prints the same way on the next visit or device. Only the four
  # supported sizes and two column counts are accepted. A bulk control sends the
  # one dimension it changed, so a mixed set keeps the other dimension as it is.
  def requested_layout(require_all: true)
    attributes = {}

    if params.key?(:size)
      size = params[:size].to_s
      return unless SongbookEntry::SIZES.include?(size)
      attributes[:size] = size
    end

    if params.key?(:columns)
      columns = params[:columns].to_s
      return unless SongbookEntry::COLUMN_STRINGS.include?(columns)
      attributes[:columns] = columns.to_i
    end

    return if attributes.empty?
    return if require_all && attributes.size < 2

    attributes
  end

  def render_layout_error
    render json: { error: t("songbooks.errors.layout") }, status: :unprocessable_content
  end

  # The request order is the set order, so this resolves tokens against active
  # pages and drops anything unknown, expired, or repeated without disturbing
  # the order that survived. One sheet or several arrive the same way, and a
  # request that arrives with more than a set may hold is cut to size.
  def requested_lyrics
    tokens = Array(params[:lyric_tokens].presence || params[:lyric_token])
      .map(&:to_s)
      .uniq
      .first(Songbook.new_book_limit)
    by_token = Lyric.active.where(token: tokens).index_by(&:token)

    tokens.filter_map { |token| by_token[token] }
  end

  # The creation marker is the strongest signal; otherwise the set is this
  # visit's if one of its songs was generated in this visit.
  def songbook_made_by_visit?
    @created_songbook.present? || @songbook.lyrics.where(token: visit.sheets).exists?
  end

  # The generation event belongs to the page that was just made, so it follows
  # the visitor here instead of disappearing with the single-page redirect.
  def generated_page_key
    token = session[:generated_lyric_token]
    return unless token && @songbook.lyrics.exists?(token: token)

    session.delete(:generated_lyric_token)
    token
  end

  # The creation event reports a set that came into being, not a row that was
  # inserted, and it carries how the set was started. It follows the same
  # one-shot session flag as a generation, so it fires on the visit that crossed
  # the threshold and never on a later one.
  def created_songbook
    return unless session[:created_songbook_token] == @songbook.token

    size = session.delete(:created_songbook_size) || @songbook.entries.size
    origin = session.delete(:created_songbook_origin)
    session.delete(:created_songbook_token)

    { size: size, origin: origin }
  end

  def songbook_not_found
    if request.format.json?
      head :not_found
    else
      redirect_to root_path, alert: t("songbooks.errors.expired")
    end
  end
end
