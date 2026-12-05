module LessonsHelper
  YOUTUBE_VIDEO_ID_PATTERN = /\A[A-Za-z0-9_-]+\z/

  LESSON_SECTION_PARTIALS = {
    "introduction" => "lessons/sections/introduction",
    "ai_tutor" => "lessons/sections/ai_tutor",
    "materials" => "lessons/sections/materials",
    "progress" => "lessons/sections/progress",
    "quiz_results" => "lessons/sections/quiz_results",
    "quiz" => "lessons/sections/quiz",
    "rating" => "lessons/sections/rating"
  }.freeze

  def lesson_section_partial(section)
    LESSON_SECTION_PARTIALS.fetch(section)
  end

  # Attributes for a link to the previous or next lesson. A locked lesson keeps its href
  # but opens the shared locked dialog instead (see LockedContentHelper).
  def adjacent_lesson_link_attributes(lesson, direction, class_name)
    { href: course_lesson_path(@course, lesson), rel: (direction == :previous ? "prev" : "next"), class: class_name }
      .deep_merge(locked_lesson_link_attributes(@course, @locked_lessons[lesson.id]))
  end

  # Slides layout: the tutor stays outside the steps so it is available throughout,
  # and progress, answer feedback and rating are grouped into one closing summary step.
  LESSON_SLIDE_SUMMARY_SECTIONS = %w[progress quiz_results rating].freeze
  # Materials whose video is scaled to fill its step rather than scrolling.
  LESSON_SLIDE_FIT_KINDS = %w[video_upload video_url].freeze

  # Wraps a material's video so the slides layout can size it to fill the step; otherwise the video as is.
  def slide_fit_media(fit, &block)
    content = capture(&block)
    return content unless fit

    tag.div(class: "slide-fit-media") { tag.div(content, class: "slide-fit-frame") }
  end

  # Steps in the lesson's presentation order, ending with the summary (or an enrol step). Each is { id:, title:, html:, acknowledge_url:, fit: }.
  # Sections that render nothing for this viewer (no materials, no quiz, not enrolled) are skipped.
  def lesson_slide_steps(lesson)
    steps = []

    lesson.effective_section_order.each do |section|
      case section
      when "ai_tutor", *LESSON_SLIDE_SUMMARY_SECTIONS
        # The tutor sits above the deck; the summary is added last, however the sections are ordered.
        next
      when "materials"
        steps.concat(lesson_material_slide_steps(lesson))
      else
        html = render(lesson_section_partial(section))
        next if lesson_slide_blank?(html)

        steps << { id: "lesson-step-#{section}", title: lesson_slide_title(section), html: html }
      end
    end

    summary = safe_join(LESSON_SLIDE_SUMMARY_SECTIONS.map { |section| render(lesson_section_partial(section)) })
    if lesson_slide_blank?(summary)
      # Nothing to summarise means the viewer is not enrolled: close the deck by inviting them to enrol.
      enrol = render("lessons/enrol_prompt", variant: :step)
      steps << { id: "lesson-step-enrol", title: t("lessons.slides.enrol_title"), html: enrol } unless lesson_slide_blank?(enrol)
    else
      steps << { id: "lesson-step-summary", title: t("lessons.slides.summary"), html: summary }
    end
    steps
  end

  # "Lesson 3 of 12": the lesson's place in the list the viewer can see.
  # Pass the same list the Progress sidebar uses so both numbers agree.
  def lesson_position_label(lesson, lessons)
    index = lessons.index(lesson)
    return if index.nil?

    t("lessons.breadcrumb.position", number: index + 1, total: lessons.size, **terms)
  end

  # Browser tab title, e.g. "Lesson 3 of 12: Course Overview", so open tabs can be told apart.
  def lesson_page_title(lesson, lessons)
    [ lesson_position_label(lesson, lessons), lesson.title ].compact.join(": ")
  end

  def lesson_progress_ring(progress, classes: nil)
    pct = progress.completion_percentage.round
    circ = (2 * Math::PI * 20).round(2)
    offset = (circ * (1 - pct / 100.0)).round(2)
    ring_color = "var(--btn-primary-bg, #4f46e5)"

    # No vector-effect: non-scaling-stroke measures the dash in screen pixels, so the
    # arc stopped matching the circle (0% showed an arc). The arc is left out at 0%
    # because a round linecap still draws a dot at zero length.
    tag.svg(class: classes, width: "52", height: "52", viewBox: "0 0 48 48", fill: "none", role: "progressbar", "aria-label": t("lessons.show.progress", **terms), "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": pct) do
      safe_join([
        tag.circle(cx: "24", cy: "24", r: "20", class: "stroke-gray-200 dark:stroke-[#4b5563]", "stroke-width": "6", fill: "none"),
        (tag.circle(cx: "24", cy: "24", r: "20", stroke: ring_color, "stroke-width": "6", fill: "none", "stroke-dasharray": circ.to_s, "stroke-dashoffset": offset.to_s, "stroke-linecap": "round", transform: "rotate(-90 24 24)") if pct.positive?),
        tag.text("#{pct}%", x: "24", y: "24", "text-anchor": "middle", "dominant-baseline": "central", "font-size": "10", fill: "currentColor", "font-weight": "600")
      ].compact)
    end
  end

  # Returns a hash describing the lesson's current intro video, or nil if none.
  def lesson_current_video_summary(lesson)
    if lesson.intro_video.attached?
      {
        label: "Uploaded file",
        detail: "#{lesson.intro_video.filename} (#{number_to_human_size(lesson.intro_video.byte_size)})"
      }
    elsif lesson.video_url.present?
      {
        label: "External URL",
        detail: lesson.video_url
      }
    end
  end

  TUTOR_PROVIDER_LABELS = {
    "chatbar" => "ChatBar AI",
    "anam" => "Anam Avatar",
    "tavus" => "Tavus Avatar",
    "custom" => "Custom embed"
  }.freeze

  # Short label for the admin lessons table, e.g. "YouTube" or "Upload"; nil when there's no video.
  def lesson_video_source_label(lesson)
    return "Upload" if lesson.intro_video.attached?
    return if lesson.video_url.blank?

    host = URI.parse(lesson.video_url.strip).host.to_s.sub(/\Awww\./, "").downcase
    if host.end_with?("youtube.com") || host == "youtu.be"
      "YouTube"
    elsif host.end_with?("vimeo.com")
      "Vimeo"
    else
      "URL"
    end
  rescue URI::InvalidURIError
    "URL"
  end

  # Short label for the admin lessons table; nil unless a tutor will actually show
  # (provider chosen, display mode on and the provider's credentials/embed filled in).
  def lesson_tutor_label(lesson)
    return unless lesson.cbai_enabled? || lesson.anam_enabled? || lesson.tavus_enabled? || lesson.custom_tutor_enabled?

    TUTOR_PROVIDER_LABELS[lesson.ai_tutor_provider_or_default]
  end

  # Returns an HTML-safe <iframe> or <video> tag for the given URL, or nil if blank/unrecognized.
  # If poster_url is given, an iframe-based embed is rendered as a click-to-play thumbnail and
  # a direct video URL gets the poster attribute.
  def lesson_video_embed(url, poster_url: nil)
    return nil if url.blank?

    uri = begin
      URI.parse(url.strip)
    rescue URI::InvalidURIError
      return nil
    end
    return nil unless uri.host

    host = uri.host.sub(/\Awww\./, "").downcase

    embed_src =
      case host
      when "youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be", "youtube-nocookie.com"
        youtube_embed_url(uri, host)
      when "vimeo.com"
        vid = uri.path.delete_prefix("/").split("/").first
        vid.present? ? "https://player.vimeo.com/video/#{vid}" : nil
      when "player.vimeo.com"
        url
      end

    if embed_src
      if poster_url.present?
        iframe_src = embed_src + (embed_src.include?("?") ? "&" : "?") + "autoplay=1"
        render_click_to_play_iframe(iframe_src, poster_url)
      else
        content_tag(:div, class: "relative w-full mb-6", style: "padding-top:56.25%") do
          tag.iframe(
            src: embed_src,
            class: "absolute inset-0 w-full h-full rounded-lg border border-gray-200",
            allow: "accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture",
            allowfullscreen: true,
            referrerpolicy: "strict-origin-when-cross-origin",
            loading: "lazy"
          )
        end
      end
    elsif uri.path.match?(/\.(mp4|webm|ogg)\z/i)
      video_attrs = { controls: true, class: "w-full mb-6 rounded-lg border border-gray-200" }
      video_attrs[:poster] = poster_url if poster_url.present?
      content_tag(:video, video_attrs) do
        tag.source(src: url)
      end
    end
  end

  # Video and ChatBar materials must be started before "Mark as complete" unlocks.
  # Returns :video or :chatbar, or nil when there is nothing on the page to start.
  def material_engagement(material)
    case material.kind
    when "video_upload" then :video if material.video_file.attached?
    when "video_url" then :video if lesson_video_embed(material.url)
    when "chatbar" then :chatbar if material.chatbar_token.present?
    end
  end

  PROMPT_BODY_CHAR_LIMIT = 8_000

  #
  # Single source of truth for the AI question-generation prompt. Prompt
  # text could perhaps go in a prompt files directory, especially if we
  # add further prompts.
  #
  # Called with no keyword args to produce the UI preview (placeholders shown);
  # called with real values by the controller when building the actual task payload.
  #
  def question_generation_prompt(lesson, focus: nil, count: nil, kind: nil)
    body = strip_tags(lesson.body.to_s).squish
    body_section =
      if body.blank?
        "(no #{terms[:lesson_l]} body provided — rely on indexed #{terms[:lesson_l]} materials)"
      elsif body.length > PROMPT_BODY_CHAR_LIMIT
        "#{body[0, PROMPT_BODY_CHAR_LIMIT]}…[truncated]"
      else
        body
      end

    kind_instruction =
      case kind
      when "multiple_choice" then "Each question must be a multiple-choice question with 4 plausible options; exactly one correct."
      when "true_false"      then "Each question must be a true/false question. `choices` must be [\"True\", \"False\"] and `correct_answer` must be \"True\" or \"False\"."
      when "free_text"       then "Each question must be a short-answer / free-text question. Omit `choices`; put the model answer in `correct_answer`."
      when nil               then "{kind_instruction — depends on Question kind selected}"
      else                        "Mix kinds across multiple_choice, true_false, and free_text as appropriate."
      end

    focus_line =
      if focus.nil?
        "Instructor focus: {focus — from form, blank = cover broadly}"
      elsif focus.present?
        "Instructor focus: #{focus}"
      else
        "Instructor focus: (none — cover the #{terms[:lesson_l]} broadly)"
      end

    count_str = count.nil? ? "{count}" : count.to_s

    <<~PROMPT
      You are an expert learning designer. Generate quiz questions based ONLY on the
      SOURCE MATERIAL that is appended after the final marker line at the very
      bottom of this prompt.

      === #{terms[:lesson].upcase} METADATA (context only — NEVER a source for questions) ===
      Title: #{lesson.title}
      Description: #{body_section}
      === END METADATA ===

      IMPORTANT — READ CAREFULLY:
      - The #{terms[:lesson]} Title and Description above is METADATA ONLY. It exists to give you context.
        You MUST NOT write any questions based solely on the title.
      - The ONLY text you may use to write questions is the SOURCE MATERIAL that
        appears below the final marker line at the bottom of this prompt.
      - Every question and every correct answer MUST be verifiable from the
        appended SOURCE MATERIAL.

      #{focus_line}

      TASK:
      Generate exactly #{count_str} questions answerable from the appended SOURCE MATERIAL.
      #{kind_instruction}

      Rules:
      - `correct_answer` MUST be the exact text of the correct choice (not an index) for multiple_choice and true_false.
      - `points` is a non-negative integer (default 1).
      - `explanation` is a short (≤2 sentence) rationale shown to the learner after answering.

      Output format — respond with ONLY a single JSON object, no prose, no
      markdown fences, in this exact shape:

      {
        "questions": [
          {
            "prompt": "string — the question text",
            "kind": "multiple_choice" | "true_false" | "free_text",
            "choices": ["string", "..."],
            "correct_answer": "string",
            "points": 1,
            "explanation": "string"
          }
        ]
      }

      Everything below this line is the SOURCE MATERIAL. Use ONLY this text to
      write the questions. Ignore the metadata above.
      ===================== SOURCE MATERIAL BEGINS BELOW =====================
    PROMPT
  end

  def question_generation_prompt_preview(lesson)
    question_generation_prompt(lesson)
  end

  def quiz_answer_result(answer, lesson)
    question = answer.question

    if question.free_text?
      return result_descriptor("Pending", "bg-amber-50 text-amber-700 border-amber-200") if answer.ai_score.blank?

      if answer.ai_score >= lesson.free_text_pass_level
        result_descriptor("Marked #{answer.ai_score}/10", "bg-green-50 text-green-700 border-green-200")
      else
        result_descriptor("Marked #{answer.ai_score}/10", "bg-amber-50 text-amber-700 border-amber-200")
      end
    elsif question.answer_correct?(answer.answer_text)
      result_descriptor("Correct", "bg-green-50 text-green-700 border-green-200")
    else
      result_descriptor("Incorrect", "bg-red-50 text-red-700 border-red-200")
    end
  end

  def quiz_answer_correct?(answer, lesson)
    question = answer.question

    if question.free_text?
      answer.ai_score.present? && answer.ai_score >= lesson.free_text_pass_level
    else
      question.answer_correct?(answer.answer_text)
    end
  end

  private

  def lesson_material_slide_steps(lesson)
    lesson.lesson_materials.map.with_index do |material, index|
      acknowledged = material.acknowledged_by?(@enrollment)
      fit = lesson_slide_fit?(material)
      html = render("lesson_materials/material", material: material, course: @course, lesson: lesson,
                                                 enrollment: @enrollment, acknowledged: acknowledged, collapsible: false, fit_media: fit)
      # The quiz's "view required materials" link points at #lesson-materials.
      html = safe_join([ tag.span(id: "lesson-materials"), html ]) if index.zero?
      {
        id: "lesson-step-material-#{material.id}",
        title: material.title,
        html: html,
        fit: fit,
        acknowledge_url: (@enrollment && !acknowledged ? acknowledge_course_lesson_lesson_material_path(@course, lesson, material) : nil)
      }
    end
  end

  # Videos, and ChatBar sessions shown as a video (a poster above the start button), fill their step.
  def lesson_slide_fit?(material)
    return true if LESSON_SLIDE_FIT_KINDS.include?(material.kind)

    material.kind == "chatbar" && material.chatbar_layout != "columns" && material.poster_image.attached?
  end

  # A section that rendered nothing for this viewer. Ignores HTML comments, such as the partial
  # BEGIN / END markers development adds (annotate_rendered_view_with_filenames).
  def lesson_slide_blank?(html)
    html.to_s.gsub(/<!--.*?-->/m, "").blank?
  end

  def lesson_slide_title(section)
    case section
    when "introduction" then t("lessons.slides.introduction")
    when "quiz" then terms[:quiz]
    else t("lessons.section_order.sections.#{section}", **terms)
    end
  end

  def youtube_embed_url(uri, host)
    path_parts = uri.path.to_s.split("/").reject(&:blank?)
    video_id =
      if host == "youtu.be"
        path_parts.first
      elsif path_parts.first == "watch"
        Rack::Utils.parse_query(uri.query.to_s)["v"]
      elsif %w[embed shorts live].include?(path_parts.first)
        path_parts.second
      end

    video_id = video_id.to_s
    return unless video_id.match?(YOUTUBE_VIDEO_ID_PATTERN)

    "https://www.youtube.com/embed/#{video_id}?enablejsapi=1"
  end

  def result_descriptor(label, classes)
    { label: label, classes: classes }
  end

  def render_click_to_play_iframe(iframe_src, poster_url)
    content_tag(:div,
                class: "relative w-full mb-6 group cursor-pointer",
                style: "padding-top:56.25%",
                data: { lesson_video_poster: "1", iframe_src: iframe_src }) do
      img = image_tag(poster_url, class: "absolute inset-0 w-full h-full object-cover rounded-lg border border-gray-200", alt: "Video poster")
      overlay = content_tag(:div, class: "absolute inset-0 flex items-center justify-center") do
        content_tag(:div, "▶", class: "flex items-center justify-center w-16 h-16 rounded-full bg-black bg-opacity-60 text-white text-2xl group-hover:bg-opacity-80")
      end
      safe_join([ img, overlay ])
    end
  end
end
