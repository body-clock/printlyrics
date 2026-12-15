module PrintingGuidesHelper
  def songbook_faq_answer(question)
    variant = SongbookCheckout.enabled? && %i[count account].include?(question) ? :with_upgrade : :body
    t("printing_guides.songbook.faq.questions.#{question}.#{variant}")
  end
end
