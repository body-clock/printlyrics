class LyricsController < ApplicationController
  include LyricSearch

  rescue_from ActiveRecord::RecordNotFound, with: :lyric_not_found

  def new
    @lyric = Lyric.new
    @songbook = songbook_context
    if @songbook&.full?
      return redirect_to @songbook, alert: t("songbooks.errors.at_capacity", limit: @songbook.song_limit)
    end

    expose_markdown_twin(html_path: root_path, markdown_path: "/index.md")
    respond_to do |format|
      format.html
      format.md { render layout: false }
    end
  end

  def create
    @songbook = songbook_context

    creation = LyricPageCreation.new(
      attributes: lyric_params,
      catalog_token: params[:catalog_token]
    )

    unless creation.save
      @lyric = creation.lyric
      # A valid lyric whose verified metadata was rejected can only fail again
      # with the same token, so the form falls back to manual entry.
      @catalog_token = @lyric.errors.empty? ? nil : params[:catalog_token]
      flash.now[:alert] = lyric_failure_message(@lyric)
      return render :new, status: :unprocessable_content
    end

    @lyric = creation.lyric
    session[:generated_lyric_token] = @lyric.token
    redirect_to destination_for(@lyric)
  end

  def show
    @full_songbook_token = session.delete(:full_songbook_token)
    @lyric = Lyric.renew_retention!(params[:token])
    if session[:generated_lyric_token] == @lyric.token
      @generated_page_key = @lyric.token
      session.delete(:generated_lyric_token)
    end
    remember_visit_sheet(@generated_page_key)

    # The second sheet is where the songbook offer appears, so the account ask
    # waits: two competing prompts on one page would make neither one clear.
    # Once the offer is settled, a later sheet can ask again.
    @account_prompt = account_prompt_for?(
      @generated_page_key.present? || visit.sheets.include?(@lyric.token)
    ) && !visit.offer_pending?
  end

  private

  # Adding a song keeps the set in the URL, so the entry form, the search
  # results, and the select buttons all carry it without any session state. An
  # unknown or expired token simply means the visitor generates a single page.
  def songbook_context
    return if params[:songbook].blank?

    Songbook.active.find_by(token: params[:songbook])
  end

  def destination_for(lyric)
    return lyric unless @songbook

    # The song that turns a one-song songbook into a set is the moment the set
    # exists, and the only moment the creation event reports.
    was_a_set = @songbook.a_set?
    @songbook.append!(lyric)
    remember_created_songbook(@songbook, origin: "add_song") unless was_a_set

    @songbook
  rescue Songbook::LimitReached
    flash[:alert] = t("songbooks.errors.full", limit: @songbook.song_limit)
    session[:full_songbook_token] = @songbook.token
    lyric
  end

  def lyric_params
    params.require(:lyric).permit(:title, :artist, :lyrics)
  end

  def lyric_failure_message(lyric)
    return t("lyrics.errors.blank") if lyric.errors[:lyrics].any?
    return lyric.errors.full_messages.to_sentence if lyric.errors.any?

    t("lyrics.errors.metadata")
  end

  def lyric_not_found
    redirect_to root_path, alert: t("lyrics.errors.expired")
  end
end
