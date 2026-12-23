# One place on an account's shelf.
#
# A lyric sheet and a songbook are different records but the same product idea
# here: something the visitor made and wants to print again. The row is
# polymorphic so the shelf has one count and one cap, and the item keeps a nil
# expiry while it is on the shelf.
class SavedItem < ApplicationRecord
  LIMIT = 10
  ITEM_TYPES = %w[Lyric Songbook].freeze

  belongs_to :user
  belongs_to :item, polymorphic: true

  validates :item_type, inclusion: { in: ITEM_TYPES }
  validates :item_id, uniqueness: { scope: %i[user_id item_type] }

  class LimitReached < StandardError; end

  # The types come from a fixed map rather than `constantize`, so a request can
  # only ever reach the two records the shelf is for.
  def self.item_class(type)
    { "Lyric" => Lyric, "Songbook" => Songbook }[type]
  end

  def self.find_active(type, token)
    item_class(type)&.active&.find_by(token: token)
  end

  # An upgrade can happen after a shelf loaded its copy, so check the current
  # book in the database. A saved or upgraded book keeps every song it holds.
  def self.keeps?(item)
    return true if exists?(item: item)
    return Songbook.where.not(upgraded_at: nil).exists?(id: item.id) if item.is_a?(Songbook)

    item.is_a?(Lyric) &&
      Songbook.joins(:entries).where(expires_at: nil).exists?(songbook_entries: { lyric_id: item.id })
  end

  def self.add(user:, item:)
    unless ITEM_TYPES.include?(item.class.name)
      raise ArgumentError, "#{item.class.name} cannot be saved to a library"
    end

    transaction do
      user.with_lock { find_by(user:, item:) || add_to_library(user, item) }
    end
  end

  def self.add_to_library(user, item)
    raise LimitReached if user.saved_items.count >= LIMIT

    create!(user:, item:).tap { item.preserve! }
  end
  private_class_method :add_to_library

  # Release a free book before asking whether any other book keeps its songs.
  def release!
    transaction do
      destroy!
      next if item.nil? || SavedItem.keeps?(item)

      item.release!
      release_songbook_lyrics if item.is_a?(Songbook)
    end
  end

  private

  def release_songbook_lyrics
    item.lyrics.find_each do |lyric|
      lyric.release! unless SavedItem.keeps?(lyric)
    end
  end
end
