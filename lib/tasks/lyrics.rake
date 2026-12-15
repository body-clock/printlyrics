namespace :lyrics do
  desc "Delete expired lyric pages, songbooks and search misses"
  task purge_expired: :environment do
    lyrics = Lyric.purge_expired!
    songbooks = Songbook.purge_expired!
    misses = SearchMiss.purge_expired!

    puts "Deleted #{lyrics} expired lyric #{'page'.pluralize(lyrics)} " \
      "and #{songbooks} expired #{'songbook'.pluralize(songbooks)}."
    puts "Deleted #{misses} expired search #{'miss'.pluralize(misses)}."
  end
end
