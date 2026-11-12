module Shared
  class NavbarComponent < ViewComponent::Base
    def nav_link(label, path)
      helpers.link_to(label, path,
                      aria: { current: ("page" if helpers.current_page?(path)) },
                      data: { action: "click->navbar#close" })
    end
  end
end
