RSpec.describe ContactForm do
  let(:contact_form) { described_class.new(params) }
  let(:params) do
    { name: name }
  end

  describe ".default_from_email" do
    it "returns a sensible default" do
      expect(described_class.default_from_email).to eq(
        Rails.application.credentials.contact_email
      )
    end
  end

  describe "::DEFAULT_FROM_NAME" do
    it "returns a sensible default" do
      expect(described_class::DEFAULT_FROM_NAME).to eq "Contact Form"
    end
  end

  describe "::DEFAULT_SUBJECT" do
    it "returns a sensible default" do
      expect(described_class::DEFAULT_SUBJECT).to eq <<~SUBJECT.strip
        Medicine Songs - Contact Form
      SUBJECT
    end
  end

  describe "sender and reply-to (rb#16)" do
    let(:site_email) { "contact@example.com" }
    let(:params) { { name: name, email: email, message: "Hello" } }
    let(:mail) { Mail.new(contact_form.headers) }

    before do
      allow(described_class).to receive(:default_from_email).and_return(site_email)
    end

    context "when the name holds a URL" do
      let(:name) { ":https://spam.example/promo_offer/xyz:" }
      let(:email) { "visitor12@example.org" }

      it "sends from the site address" do
        expect(mail.smtp_envelope_from).to eq site_email
      end

      it "replies to the visitor" do
        expect(mail.reply_to).to eq [email]
      end
    end

    context "when the email's local part ends in a dot" do
      let(:name) { "Jane" }
      let(:email) { "a.b.cd.@example.org" }

      it "sends from the site address" do
        expect(mail.smtp_envelope_from).to eq site_email
      end
    end

    context "without an email" do
      let(:name) { "Jane" }
      let(:email) { "" }

      it "sets no reply-to" do
        expect(mail.reply_to).to be_nil
      end
    end
  end

  describe "#headers[:from]" do
    before do
      allow(described_class).to receive(:default_from_email).and_return("contact@example.com")
    end

    context "with a name" do
      let(:name) { FFaker::Name.name }

      it "returns the name" do
        expect(contact_form.headers[:from]).to match name
      end
    end

    context "without a name" do
      let(:name) { nil }

      it "returns the default name" do
        expect(contact_form.headers[:from]).to match ContactForm::DEFAULT_FROM_NAME
      end
    end
  end
end
