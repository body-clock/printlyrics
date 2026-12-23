class SetlistsController < ApplicationController
  rate_limit to: 10, within: 3.minutes, only: :create,
    with: -> { redirect_to new_setlist_path, alert: t("setlists.errors.limited"), status: :see_other }
  before_action :require_setlists, only: %i[new create]
  before_action :find_setlist, only: %i[show fill_book]

  def new
    @setlist_text = SetlistText.new
  end

  def create
    @setlist_text = SetlistText.new(list: params.expect(setlist: [ :list ])[:list])
    setlist = @setlist_text.save
    return redirect_to setlist, status: :see_other if setlist

    render :new, status: :unprocessable_content
  end

  def show
    @songs = @setlist.songs.to_a
  end

  def fill_book
    first_fill = @setlist.songbook.nil?
    songbook = @setlist.fill_book!
    return redirect_to @setlist, alert: t("setlists.errors.nothing_found"), status: :see_other unless songbook

    remember_created_songbook(songbook, origin: "setlist") if first_fill
    redirect_to songbook, status: :see_other
  end

  private

  def require_setlists
    redirect_to root_path unless Setlist.enabled?
  end

  def find_setlist
    @setlist = Setlist.find_by(token: params[:token])
    redirect_to root_path, alert: t("setlists.errors.missing") unless @setlist
  end
end
