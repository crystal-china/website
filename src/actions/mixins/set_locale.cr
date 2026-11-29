module SetLocale
  macro included
    before set_locale
  end

  private def set_locale : Lucky::Response | Lucky::ActionPipes::Continue
    requested_locale = params.get?(:locale)
    locale = requested_locale || session.get?(:locale) || Rosetta.default_locale

    unless locale.in?(Rosetta.available_locales)
      return Rosetta.with_locale(Rosetta.default_locale) { error_response(status: 400) }
    end

    Rosetta.locale = locale
    session.set(:locale, locale) if requested_locale

    continue
  end
end
