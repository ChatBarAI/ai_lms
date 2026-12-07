require "test_helper"

class CourseRatingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @course = courses(:algebra)
    @course.update!(rating_mode: "course")
    @enrollment = enrollments(:student_in_algebra)
  end

  def complete_course
    @course.lessons_required_for_completion.each do |lesson|
      @enrollment.progresses.find_or_initialize_by(lesson: lesson).update!(status: :completed)
    end
  end

  test "create requires auth" do
    post course_rating_path(@course), params: { course_rating: { stars: 5 } }
    assert_redirected_to new_user_session_path
  end

  test "student who completed the course can rate it" do
    complete_course
    sign_in users(:student)

    assert_difference -> { CourseRating.count }, 1 do
      post course_rating_path(@course), params: { course_rating: { stars: 4, comment: "Great course" } }
    end
    assert_redirected_to course_path(@course)
    rating = CourseRating.find_by!(user: users(:student), course: @course)
    assert_equal 4, rating.stars
    assert_equal "Great course", rating.comment
  end

  test "student who has not completed the course cannot rate it" do
    sign_in users(:student)

    assert_no_difference -> { CourseRating.count } do
      post course_rating_path(@course), params: { course_rating: { stars: 4 } }
    end
    assert_redirected_to course_path(@course)
    assert_match "once you have completed it", flash[:alert]
  end

  test "rating is blocked when the course rating mode excludes the course" do
    complete_course
    @course.update!(rating_mode: "lessons")
    sign_in users(:student)

    assert_no_difference -> { CourseRating.count } do
      post course_rating_path(@course), params: { course_rating: { stars: 4 } }
    end
    assert_match "turned off", flash[:alert]
  end

  test "student can update and remove their own course rating" do
    complete_course
    rating = CourseRating.create!(user: users(:student), course: @course, stars: 2)
    sign_in users(:student)

    patch course_rating_path(@course), params: { course_rating: { stars: 5, comment: "Changed my mind" } }
    assert_equal 5, rating.reload.stars

    assert_difference -> { CourseRating.count }, -1 do
      delete course_rating_path(@course)
    end
  end

  test "another student's rating is never touched" do
    rating = CourseRating.create!(user: users(:student), course: @course, stars: 2)
    sign_in users(:other_student)

    delete course_rating_path(@course)
    assert_response :not_found
    assert CourseRating.exists?(rating.id)
  end

  test "completed course page shows the course rating form" do
    complete_course
    sign_in users(:student)

    get course_path(@course)
    assert_response :success
    assert_select "#course-rating form[action=?]", course_rating_path(@course)
  end

  test "course page has no course rating form before completion" do
    sign_in users(:student)

    get course_path(@course)
    assert_response :success
    assert_select "#course-rating", count: 0
  end

  test "a completed lesson asks for the course rating once, until the student rates" do
    complete_course
    sign_in users(:student)

    get course_lesson_path(@course, lessons(:intro))
    assert_select "#course-rating", count: 1

    CourseRating.create!(user: users(:student), course: @course, stars: 5)
    get course_lesson_path(@course, lessons(:intro))
    assert_select "#course-rating", count: 0
  end

  test "lesson ratings are hidden when the course rates only itself" do
    progresses(:student_intro).update!(status: :completed)
    sign_in users(:student)

    get course_lesson_path(@course, lessons(:intro))
    assert_select "#lesson-rating", count: 0
  end
end
