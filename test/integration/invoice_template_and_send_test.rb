require "test_helper"

# Covers: new invoice pre-filled from the last one, the send page shown after
# creating, sending from it, and users only reaching their own records.
class InvoiceTemplateAndSendTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  # The scaffolded fixtures in test/fixtures don't match the schema; build data here.
  self.fixture_table_names = []
  parallelize(workers: 1)

  setup do
    ActionMailer::Base.deliveries.clear
    @user = User.create!(email: "owner@example.com", password: "password123", fullname: "Owner",
                         business_name: "Owner Sarl", street: "Rue 1", city: "Fribourg",
                         bank_name: "Bank", iban: "CH00", bic: "BIC", account_number: "1", phone_number: "+41")
    @client = @user.clients.create!(client_name: "Heirloom", client_address: "Main St",
                                    client_city: "Town", client_email: "billing@client.example", contact_name: "Ann")
    @fee   = @user.services.create!(description: "service fee for the month", days_worked: 1, rate: 9250)
    @extra = @user.services.create!(description: "extra fee", days_worked: 1, rate: 4000)
    @last  = @user.bills.create!(client: @client, client_name: "Heirloom", client_email: "billing@client.example",
                                 bill_date: Date.new(2026, 11, 2), currency: "CHF", cc: "boss@client.example",
                                 description: "2026.10 services for October 2026", subject: "Oct 2026 services",
                                 service_ids: [@fee.id, @extra.id])

    @other = User.create!(email: "other@example.com", password: "password123")
    @other_client = @other.clients.create!(client_name: "Other", client_address: "x", client_city: "y", client_email: "z@example.com")
    @other_bill = @other.bills.create!(client: @other_client, bill_date: Date.new(2026, 11, 1))
    @other_service = @other.services.create!(description: "not yours", days_worked: 1, rate: 1)
  end

  test "template shifts months by the gap since the last bill" do
    bill = InvoiceTemplate.new(@user, on: Date.new(2026, 12, 17)).build
    assert_equal @client.id, bill.client_id
    assert_equal [@fee.id, @extra.id].sort, bill.service_ids.sort
    assert_equal "CHF", bill.currency
    assert_equal "boss@client.example", bill.cc
    assert_equal "2026.11 services for November 2026", bill.description
    assert_equal "Nov 2026 services", bill.subject
  end

  test "month shifting keeps the user's own style" do
    assert_equal "2027.1 work", InvoiceTemplate.shift("2026.12 work", 1)
    assert_equal "2026.10 invoice", InvoiceTemplate.shift("2026.09 invoice", 1)
    assert_equal "2026.12 november services", InvoiceTemplate.shift("2026.11 october services", 1)
    assert_equal "Invoice for September 2026", InvoiceTemplate.shift("Invoice for August 2026", 1)
    assert_equal "Thank you, may we", InvoiceTemplate.shift("Thank you, may we", 1)
    assert_equal "same month", InvoiceTemplate.shift("same month", 0)
  end

  test "new invoice form is pre-filled and shows the last invoice" do
    sign_in @user
    get new_bill_path
    assert_response :success
    assert_includes response.body, "Your last invoice"
    assert_includes response.body, "Oct 2026 services"           # last subject, in the panel
    assert_select "textarea#bill_description", text: /services for [A-Z][a-z]+ 20\d\d/ # shifted description
    assert_select "input#bill_cc[value=?]", "boss@client.example"
    assert_select "select#client_id_select option[selected][value=?]", @client.id.to_s
  end

  test "a user's first invoice has no template" do
    sign_in @other
    @other_bill.destroy
    get new_bill_path
    assert_response :success
    assert_not_includes response.body, "Your last invoice"
  end

  test "creating goes to the send page and sending emails the PDF" do
    sign_in @user
    post bills_path, params: { bill: { client_id: @client.id, service_ids: [@fee.id, @other_service.id],
                                       bill_date: "2026-12-01", currency: "CHF", description: "2026.11 services",
                                       subject: "Nov 2026 services", cc: "boss@client.example" } }
    bill = @user.bills.order(:id).last
    assert_redirected_to bill_path(bill)
    assert_equal [@fee.id], bill.service_ids # never another user's records

    follow_redirect!
    assert_response :success
    assert_includes response.body, "Send invoice"
    assert_select "iframe[src=?]", bill_pdf_path(bill)

    post send_email_bill_path(bill), params: { bill: { client_email: "new@client.example", cc: "", subject: "Edited subject" } }
    assert_redirected_to bills_path
    mail = ActionMailer::Base.deliveries.last
    assert_equal ["new@client.example"], mail.to
    assert_equal "Edited subject", mail.subject
    assert_equal "application/pdf", mail.attachments.first.mime_type
    assert_equal "sent", bill.reload.status
  end

  test "sending requires a recipient" do
    sign_in @user
    post send_email_bill_path(@last), params: { bill: { client_email: "" } }
    assert_redirected_to bill_path(@last)
    assert_empty ActionMailer::Base.deliveries
  end

  test "users cannot reach other users' bills, clients or services" do
    sign_in @user
    get bills_path # establish the session before the 404s
    get bill_path(@other_bill)
    assert_response :not_found
    get bill_pdf_path(@other_bill)
    assert_response :not_found
    post send_email_bill_path(@other_bill)
    assert_response :not_found
    delete bill_path(@other_bill)
    assert_response :not_found
    assert Bill.exists?(@other_bill.id)
    get edit_client_path(@other_client)
    assert_response :not_found
    get edit_service_path(@other_service)
    assert_response :not_found

    patch user_path(@other), params: { user: { iban: "HACKED" } }
    assert_nil @other.reload.iban
  end
end
