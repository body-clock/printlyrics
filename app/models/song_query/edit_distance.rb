# How many edits separate two words, or nil when it takes more than the budget.
# A swap of neighboring letters counts as one. Budgets stay small, so following
# each possible edit is cheaper than comparing every letter with every other.
module SongQuery::EditDistance
  def self.within(budget, left, right)
    left, right = without_shared_start(left, right)
    shorter, longer = [ left.size, right.size ].minmax
    return if longer - shorter > budget
    return longer if shorter.zero?
    return if budget.zero?

    after_one_edit(left, right).filter_map { |pair| within(budget - 1, *pair) }.min&.succ
  end

  def self.without_shared_start(left, right)
    i = 0
    i += 1 while i < left.size && left[i] == right[i]
    [ left[i..], right[i..] ]
  end

  def self.after_one_edit(left, right)
    pairs = [ [ left[1..], right[1..] ], [ left[1..], right ], [ left, right[1..] ] ]
    pairs << [ left[2..], right[2..] ] if left.size > 1 && left[0, 2] == right[0, 2].reverse
    pairs
  end
  private_class_method :without_shared_start, :after_one_edit
end
