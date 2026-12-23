namespace :lyrics do
  desc "Delete expired lyric pages, songbooks, unused setlists and search misses"
  task purge_expired: :environment do
    lyrics = Lyric.purge_expired!
    songbooks = Songbook.purge_expired!
    setlists = Setlist.purge_unbuilt!
    misses = SearchMiss.purge_expired!

    puts "Deleted #{lyrics} expired lyric #{'page'.pluralize(lyrics)} " \
      "and #{songbooks} expired #{'songbook'.pluralize(songbooks)}."
    puts "Deleted #{setlists} unused #{'setlist'.pluralize(setlists)}."
    puts "Deleted #{misses} expired search #{'miss'.pluralize(misses)}."
  end
end
