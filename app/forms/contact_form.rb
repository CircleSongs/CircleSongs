class ContactForm < MailForm::Base
  DEFAULT_FROM_NAME = "Contact Form".freeze
  DEFAULT_SUBJECT = "Medicine Songs - Contact Form".freeze

  def self.default_from_email
    Rails.application.credentials.contact_email
  end

  attribute :name
  attribute :email, validate: /\A([\w\.%\+\-]+)@([\w\-]+\.)+([\w]{2,})\z/i, allow_blank: true
  attribute :subject
  attribute :message, validate: true
  attribute :nickname, captcha: true

  def headers
    {
      subject: subject_text,
      to: Rails.application.credentials.contact_email,
      from: from_address,
      reply_to: email.presence
    }.compact
  end

  private
    def from_name
      name.presence || DEFAULT_FROM_NAME
    end

    # Always send from the site's own address: a visitor's address as the
    # sender breaks SMTP when it is malformed (rb#16) and fails SPF/DMARC.
    # The visitor's name stays as the display name, quoted as needed.
    def from_address
      Mail::Address.new(self.class.default_from_email).tap do |address|
        address.display_name = from_name
      end.format
    end

    def subject_text
      subject.presence || DEFAULT_SUBJECT
    end
end
