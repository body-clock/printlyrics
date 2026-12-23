# Decides which source record a pasted line means, and whether that is certain.
# A list is reviewed at a glance, so a guess has to say that it is one.
class SetlistMatch
  Words = SongQuery::Words
  TITLE_LIMIT = 200
  # Everything one source answer holds. A title is only certain when no other
  # artist in the whole answer has it, not just in the few that are offered.
  POOL = 20
  CHOICES = 5

  def initialize(query, results)
    @query = SongQuery.new(query)
    @recordings = results
      .select { |result| result.title.length <= TITLE_LIMIT && result.artist.length <= TITLE_LIMIT }
      .group_by { |result| [ words(result.title), words(result.artist) ] }
      .values
  end

  # The closest record first, led by one the line names exactly.
  def candidates = ranked.first(CHOICES)

  def certain?(result)
    return true if names?(result)

    same_title = ranked.select { |other| words(other.title) == typed }
    same_title.one? && same_title.first.id == result.id
  end

  private

  # Among equals, the recording the source holds on the most albums comes first.
  # That favors the well-known version, and passes over the odd record filed
  # with its title and artist swapped.
  def ranked
    @ranked ||= @recordings.sort_by.with_index do |(result, *others), index|
      closeness = if names?(result) then 0
      elsif words(result.title) == typed then 1
      else 2
      end
      [ closeness, closeness == 2 ? 0 : -others.size, index ]
    end.map(&:first)
  end

  # Title and artist in either order, with or without a separator.
  def names?(result)
    title, artist = words(result.title), words(result.artist)
    if @query.field_parts
      parts = @query.field_parts.map { |part| words(part) }
      return true if parts == [ title, artist ] || parts == [ artist, title ]
    end
    [ title + artist, artist + title ].include?(typed)
  end

  def typed = @typed ||= words(@query.cleaned)

  def words(text)
    list = Words.clean(text).map { |word| Words.fold(word) }
    list.first == "the" && list.many? ? list.drop(1) : list
  end
end
