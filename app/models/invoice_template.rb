# Builds a new bill pre-filled from the user's most recent bill, so they keep
# the same client, services, currency, CC and wording every time.
# Dates written in the description and subject ("October 2026", "2026.10",
# "Oct") move forward by the number of months since the last bill.
class InvoiceTemplate
  MONTHS = Date::MONTHNAMES.compact.freeze  # ["January", ...]
  ABBRS  = Date::ABBR_MONTHNAMES.compact.freeze  # ["Jan", ...]

  MONTH_WORD = /(?<![[:alpha:]])(#{MONTHS.join('|')}|Sept|#{ABBRS.join('|')})(?![[:alpha:]])/i
  # Matches, in priority order:
  #   "2026.10" / "2026-10" / "2026/10"  (year then month number)
  #   "October 2026" / "Oct 2026"        (month name then year)
  #   "October" / "oct"                  (month name alone)
  PATTERN = /
    (?<!\d)(?<num_year>20\d{2})(?<sep>[.\/-])(?<num_month>0?[1-9]|1[0-2])(?!\d)
    |
    (?<name>#{MONTH_WORD.source})(?<space>\s+)(?<name_year>20\d{2})(?!\d)
    |
    (?<lone>#{MONTH_WORD.source})
  /xi

  attr_reader :last_bill

  def initialize(user, on: Date.current)
    @user = user
    @date = on
    @last_bill = user.bills.order(created_at: :desc, id: :desc).first
  end

  def build
    bill = @user.bills.new(bill_date: @date)
    return bill unless last_bill

    client = @user.clients.active.find_by(id: last_bill.client_id)
    bill.client_id   = client&.id
    bill.service_ids = last_bill.services.merge(Service.active).where(user_id: @user.id).ids
    bill.currency    = last_bill.currency
    bill.cc          = last_bill.cc
    bill.description = self.class.shift(last_bill.description, months_since_last)
    bill.subject     = self.class.shift(last_bill.subject, months_since_last)
    bill
  end

  def months_since_last
    return 0 unless last_bill&.bill_date
    from = last_bill.bill_date
    [(@date.year * 12 + @date.month) - (from.year * 12 + from.month), 0].max
  end

  # Moves every month reference in +text+ forward by +months+.
  def self.shift(text, months)
    return text if text.blank? || months.zero?

    text.gsub(PATTERN) do
      m = Regexp.last_match
      if m[:num_year]
        year, month = advance(m[:num_year].to_i, m[:num_month].to_i, months)
        padded = m[:num_month].start_with?('0') ? format('%02d', month) : month.to_s
        "#{year}#{m[:sep]}#{padded}"
      elsif m[:name]
        index = month_index(m[:name])
        year, month = advance(m[:name_year].to_i, index, months)
        "#{month_word(month, like: m[:name])}#{m[:space]}#{year}"
      elsif m[:lone] == 'may'
        m[:lone] # the word "may" in a sentence, not the month
      else
        index = month_index(m[:lone])
        _, month = advance(2000, index, months)
        month_word(month, like: m[:lone])
      end
    end
  end

  def self.advance(year, month, months)
    total = year * 12 + (month - 1) + months
    [total / 12, total % 12 + 1]
  end

  def self.month_index(word)
    w = word.downcase
    return 9 if w == 'sept'
    (MONTHS.index { |n| n.downcase == w } || ABBRS.index { |n| n.downcase == w }) + 1
  end

  # Writes month +month+ the same way +like+ was written (full or short, case).
  def self.month_word(month, like:)
    short = like.length <= 4 && !MONTHS.any? { |n| n.casecmp?(like) }
    word = short ? ABBRS[month - 1] : MONTHS[month - 1]
    if like == like.upcase && like.length > 1 then word.upcase
    elsif like == like.downcase then word.downcase
    else word
    end
  end
end
