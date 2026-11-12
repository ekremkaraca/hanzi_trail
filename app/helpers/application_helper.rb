module ApplicationHelper
  def link_to_active_review_if_present
    return if session[:review_return_to].blank?

    link_to session[:review_return_to], class: "btn btn--ghost btn--sm mb-4" do
      concat content_tag(:span, "←", class: "icon mr-1", aria: { hidden: true })
      concat "Return to Active Review"
    end
  end

  # DRY: shared "value or em-dash placeholder" used by flashcard detail rows
  def presence_or_dash(value)
    value.presence || "—"
  end
end
