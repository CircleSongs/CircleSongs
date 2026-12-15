RSpec.describe "As a guest" do
  let(:name) { FFaker::Name.name }
  let(:email) { FFaker::Internet.email }
  let(:subject_text) { FFaker::Lorem.sentence }
  let(:message) { FFaker::Lorem.sentence }

  before do
    allow(Rails.application.credentials).to receive(:contact_email).and_return("test@example.com")
    visit new_contact_form_path
  end

  scenario "I can use the contact form" do
    fill_in "Name (optional)...", with: name
    fill_in "Email (optional)...", with: email
    fill_in "Subject...", with: subject_text
    fill_in "Message...", with: message
    click_on "Submit"
    expect(page).to have_text I18n.t("contact_forms.create.success")
    expect(last_email.to).to include Rails.application.credentials.contact_email
    expect(last_email.from).to eq [Rails.application.credentials.contact_email]
    expect(last_email.reply_to).to include email
    expect(page).to have_current_path songs_path
  end

  scenario "with incomplete ContactForm data" do
    click_on "Submit"
    expect(page).to have_text "Message can't be blank"
    fill_in "Message...", with: message
    click_on "Submit"
    expect(page).to have_text I18n.t("contact_forms.create.success")
    expect(last_email.from).to include ContactForm.default_from_email
    expect(last_email.subject).to eq ContactForm::DEFAULT_SUBJECT
  end

  scenario "with a failed negative captcha" do
    fill_in "Message...", with: message
    page.execute_script("document.querySelector('#contact_form_nickname').value = 'foo'")
    click_on "Submit"
    expect(page).to have_text I18n.t("contact_forms.create.success")
    expect(last_email).to be_nil
  end
end
