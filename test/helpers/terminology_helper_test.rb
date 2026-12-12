require "test_helper"

class TerminologyHelperTest < ActionView::TestCase
  test "lowercase variants are lowercased in English" do
    I18n.with_locale(:en) do
      terms = self.terms
      assert_equal "lesson", terms[:lesson_l]
      assert_equal "course", terms[:course_l]
      assert_equal "subject", terms[:subject_l]
      assert_equal "quiz", terms[:quiz_l]
    end
  end

  test "lowercase variants keep their capital in German, which capitalises nouns" do
    I18n.with_locale(:de) do
      terms = self.terms
      assert_equal "Lektion", terms[:lesson_l]
      assert_equal "Kurs", terms[:course_l]
      assert_equal "Fach", terms[:subject_l]
    end
  end

  test "mid_sentence respects overridden terminology" do
    I18n.backend.store_translations(:en, activerecord: { models: { course: { one: "Module" } } })
    I18n.with_locale(:en) do
      assert_equal "module", terms[:course_l]
    end
  ensure
    TerminologyApplier.call
  end
end
