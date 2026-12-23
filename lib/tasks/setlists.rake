namespace :setlists do
  desc "Count pasted setlists from list to paid book, without song or buyer details"
  task report: :environment do
    lists = Setlist.where(created_at: Integer(ENV.fetch("DAYS", 30)).days.ago..)
    songs = SetlistSong.where(setlist: lists)
    books = Songbook.where(id: lists.select(:songbook_id))
    row = ->(count, label) { puts "#{count.to_s.rjust(6)}  #{label}" }

    row.call(lists.count, "Setlists pasted")
    row.call(songs.count, "Songs listed")
    row.call(songs.found.count, "Songs found or pasted")
    row.call(songs.where(status: "missing").count, "Songs not found")
    row.call(songs.pending.count, "Songs never looked up")
    row.call(books.count, "Songbooks made")
    row.call(songs.waiting.where(setlist: lists.where.not(songbook_id: nil)).distinct.count(:setlist_id),
      "Songbooks with songs still waiting")
    row.call(SongbookPurchase.where(songbook: books).where.not(paid_at: nil).count, "Paid upgrades")
  end
end
