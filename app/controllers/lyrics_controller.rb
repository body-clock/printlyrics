class LyricsController < ApplicationController
  include LyricSearch

  rescue_from ActiveRecord::RecordNotFound, with: :lyric_not_found

  def new
    @lyric = Lyric.new
    @songbook = songbook_context
    if @songbook&.full?
      return redirect_to @songbook, alert: t("songbooks.errors.at_capacity", limit: @songbook.song_limit)
    end

    @combine_sheets = !@songbook && visit.offer_shown? && visit.offer_pending?
    render_entry_form
  end

  def create
    @songbook = songbook_context

    creation = LyricPageCreation.new(attributes: lyric_params, catalog_token: params[:catalog_token])
    return render_invalid_lyric(creation.lyric) unless creation.save

    @lyric = creation.lyric
    session[:generated_lyric_token] = @lyric.token
    redirect_to destination_for(@lyric)
  end

  def show
    @full_songbook_token = session.delete(:full_songbook_token)
    @lyric = Lyric.renew_retention!(params[:token])
    record_generated_sheet
    prepare_songbook_offer
    @account_prompt = account_prompt_for?(sheet_made_by_visit?) && !visit.offer_pending?
  end

  private

  def render_entry_form
    expose_markdown_twin(html_path: root_path, markdown_path: "/index.md")
    respond_to do |format|
      format.html
      format.md { render layout: false }
    end
  end

  def render_invalid_lyric(lyric)
    @lyric = lyric
    # A valid lyric whose verified metadata was rejected can only fail again
    # with the same token, so the form falls back to manual entry.
    @catalog_token = lyric.errors.empty? ? nil : params[:catalog_token]
    flash.now[:alert] = t("lyrics.errors.metadata") if lyric.errors.empty?
    render :new, status: :unprocessable_content
  end

  def record_generated_sheet
    if session[:generated_lyric_token] == @lyric.token
      @generated_page_key = @lyric.token
      session.delete(:generated_lyric_token)
    end
    remember_visit_sheet(@generated_page_key)
  end

  def prepare_songbook_offer
    @combine_sheets = @generated_page_key.present? && visit.offer_pending?
    @show_songbook_offer = @combine_sheets && visit.show_offer!
  end

  def sheet_made_by_visit?
    @generated_page_key.present? || visit.sheets.include?(@lyric.token)
  end

  # Adding a song keeps the set in the URL, so the entry form, the search
  # results, and the select buttons all carry it without any session state. An
  # unknown or expired token simply means the visitor generates a single page.
  def songbook_context
    return if params[:songbook].blank?

    Songbook.active.find_by(token: params[:songbook])
  end

  def destination_for(lyric)
    return lyric unless @songbook

    append_to_songbook(lyric)
  rescue Songbook::LimitReached
    flash[:alert] = t("songbooks.errors.full", limit: @songbook.song_limit)
    session[:full_songbook_token] = @songbook.token
    lyric
  end

  def append_to_songbook(lyric)
    # The song that turns a one-song songbook into a set is the moment the set
    # exists, and the only moment the creation event reports.
    was_a_set = @songbook.a_set?
    @songbook.append!(lyric)
    remember_created_songbook(@songbook, origin: "add_song") unless was_a_set

    @songbook
  end

  def lyric_params
    params.require(:lyric).permit(:title, :artist, :lyrics)
  end

  def lyric_not_found
    redirect_to root_path, alert: t("lyrics.errors.expired")
  end
end
