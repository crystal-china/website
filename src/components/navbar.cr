class Navbar < BaseComponent
  needs search_scope : String? = nil

  def render : Nil
    space = context.site_space
    logo_url = space.try(&.logo_url) || Space::DEFAULT_LOGO_PATH
    source_url = space.try(&.source_url) || Space::DEFAULT_SOURCE_URL

    header class: "site-navbar" do
      div class: "flex translate-y-px flex-col items-center gap-3 border-b border-gray-300/80 bg-[#F2F4F6] pt-3 pb-3 shadow-[0_1px_2px_rgb(15_23_42/0.06)] md:flex-row md:justify-between md:pt-4 lg:h-[var(--navbar-height)] lg:translate-y-0 lg:py-0 #{page_frame_classes} #{page_gutter_classes}" do
        render_logo(logo_url: logo_url)
        render_navigation(source_url: source_url)
      end
    end
  end

  private def render_logo(*, logo_url : String) : Nil
    return if logo_url.blank?

    a href: "/", class: "inline-flex shrink-0 items-center" do
      img(
        src: Space.image_url(logo_url),
        alt: r(".logo").t,
        width: "270",
        height: "33",
        class: "h-[26px] w-[210px] object-contain sm:h-[33px] sm:w-[270px]"
      )
    end
  end

  private def render_navigation(*, source_url : String) : Nil
    nav class: "w-full md:ml-auto md:w-auto" do
      ul class: "m-0 flex list-none flex-wrap items-center justify-center gap-x-2 gap-y-2 p-0 sm:gap-x-4 md:justify-end lg:flex-nowrap lg:gap-x-2 xl:gap-x-6" do
        render_docs_link
        render_community_link
        render_source_link(source_url: source_url)
        render_account_links
      end
    end
  end

  private def render_docs_link : Nil
    li do
      if search_scope == "docs" && current_user
        render_search_button
      else
        link(
          r("common.docs").t,
          to: Docs::Markdowns.with(requested_path: "index"),
          class: nav_item_class(active: current_path.starts_with?("/docs"))
        )
      end
    end
  end

  private def render_community_link : Nil
    li do
      if search_scope == "topics" && current_user
        render_search_button
      else
        link(
          r("common.community").t,
          to: Forum::Index,
          class: nav_item_class(active: current_path.starts_with?("/forum"))
        )
      end
    end
  end

  private def render_source_link(*, source_url : String) : Nil
    return if source_url.blank?

    li do
      a(
        r(".source").t,
        href: source_url,
        class: nav_item_class
      )
    end
  end

  private def render_account_links : Nil
    me = current_user

    if me
      li class: "ml-1 flex items-center gap-2 border-l border-gray-300/70 pl-3" do
        mount Navbar::NotificationButton
        mount Navbar::UserMenu
      end
    else
      render_guest_links
    end
  end

  private def render_search_button : Nil
    open_search_dialog_on_click_script = "on click call #search_dialog.showModal()"

    button(
      r("common.search").t,
      type: "button",
      class: nav_item_class(active: true),
      script: open_search_dialog_on_click_script
    )
  end

  private def nav_item_class(*, active : Bool = false) : String
    base = "inline-flex items-center rounded-lg border px-3 py-1.5 text-sm font-medium no-underline transition-[color,background-color,border-color,box-shadow] duration-150 lg:px-2 lg:whitespace-nowrap xl:px-3"
    active_classes = "border-gray-300 bg-white text-gray-950 shadow-[0_1px_2px_rgb(15_23_42/0.08)]"
    inactive_classes = "border-transparent text-gray-700 hover:bg-gray-200 hover:text-gray-950"

    "#{base} #{active ? active_classes : inactive_classes}"
  end

  private def render_guest_links : Nil
    li do
      link(
        r("common.sign_up").t,
        to: SignUps::New,
        class: nav_item_class(active: current_path == SignUps::New.path)
      )
    end

    li do
      link(
        r("common.sign_in").t,
        to: SignIns::New.with(return_to: context.request.resource),
        class: nav_item_class(active: current_path == SignIns::New.path)
      )
    end
  end
end
