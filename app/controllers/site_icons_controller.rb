# Serves an admin-uploaded icon (SiteIcon). The markup was rebuilt by SvgIconSanitizer
# when it was stored; the headers below are a second line of defence for anyone who opens
# the URL directly: the document may load nothing and runs sandboxed.
#
# Inherits from ActionController::Base, not ApplicationController: icons are public and the
# same for everyone, so they skip sign-in, SSO and the "no-store" header for signed-in users.
class SiteIconsController < ActionController::Base
  CONTENT_SECURITY_POLICY = "default-src 'none'; style-src 'unsafe-inline'; sandbox".freeze

  def show
    icon = SiteIcon.find_by(name: params[:name])
    return head :not_found unless icon

    response.headers["Content-Security-Policy"] = CONTENT_SECURITY_POLICY
    response.headers["X-Content-Type-Options"] = "nosniff"
    # Page URLs carry ?v=<updated_at>, so a replaced icon gets a new URL and can be cached for long.
    expires_in 1.year, public: true
    send_data icon.svg, type: "image/svg+xml", disposition: "inline", filename: "#{icon.name}.svg"
  end
end
