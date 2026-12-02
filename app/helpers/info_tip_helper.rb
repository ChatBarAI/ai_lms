# A small "i" button that shows a styled tip on hover, keyboard focus or tap.
# Pure CSS (no JavaScript); the tip is linked to the button for screen readers.
#
#   info_tip(t(".help"), label: t(".about"), heading: t(".title"))
module InfoTipHelper
  TIP_BUTTON = "flex size-5 shrink-0 cursor-help items-center justify-center rounded-full border border-gray-400 " \
               "font-serif text-[11px] font-semibold italic text-gray-500 hover:border-indigo-500 hover:text-indigo-700 " \
               "focus-visible:outline-2 focus-visible:outline-indigo-500 dark:border-gray-500 dark:text-gray-300 " \
               "dark:hover:border-indigo-300 dark:hover:text-indigo-200".freeze
  TIP_BUBBLE = "pointer-events-none invisible absolute left-0 top-full z-30 mt-2 w-64 rounded-lg bg-gray-900 px-3 py-2 " \
               "text-left text-xs font-normal normal-case leading-snug tracking-normal text-white opacity-0 shadow-lg " \
               "transition-opacity group-hover/tip:visible group-hover/tip:opacity-100 group-focus-within/tip:visible " \
               "group-focus-within/tip:opacity-100 dark:bg-gray-700".freeze

  def info_tip(text, label:, heading: nil)
    id = "tip-#{SecureRandom.hex(4)}"
    tag.span(class: "group/tip relative inline-flex") do
      safe_join([
        tag.button("i", type: "button", class: TIP_BUTTON, "aria-label": label, "aria-describedby": id),
        tag.span(role: "tooltip", id: id, class: TIP_BUBBLE) do
          safe_join([ (tag.strong(heading, class: "mb-0.5 block text-amber-300") if heading), text ].compact)
        end
      ])
    end
  end
end
