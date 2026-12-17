class BillsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_bill, only: [:show, :edit, :update, :destroy, :update_status, :send_email, :pdf]
  before_action :set_template, only: [:new, :create]
  def index
    if params[:query].present?
      @bills = current_user.bills.search_by_bill_date_and_status(params[:query])
    else
      @bills = current_user.bills
    end

  end

  # The "ready to send" page shown right after an invoice is created.
  def show
  end

  def new
    @bill = @template.build
    @client = Client.new
    @clients = current_user.clients.active
    @services = current_user.services.active
  end

  def create
    @clients = current_user.clients.active
    @services = current_user.services.active
    @bill = current_user.bills.new(bill_params)

    @bill.user_fullname = current_user.fullname
    @bill.user_email = current_user.email
    @bill.user_business_name = current_user.business_name
    @bill.user_street = current_user.street
    @bill.user_city = current_user.city
    @bill.user_bank_name = current_user.bank_name
    @bill.user_iban = current_user.iban
    @bill.user_bic = current_user.bic
    @bill.user_account_number = current_user.account_number
    @bill.user_phone_number = current_user.phone_number

    selected_client = current_user.clients.find_by(id: bill_params[:client_id])

    if selected_client
      # If a client is found, assign the client's details to the bill
      @bill.client_name = selected_client.client_name
      @bill.client_address = selected_client.client_address
      @bill.client_city = selected_client.client_city
      @bill.contact_name = selected_client.contact_name
      @bill.client_phone = selected_client.client_phone
      @bill.client_email = selected_client.client_email
    else
      # If no client is found, add a custom error to @bill and stop processing
      @bill.errors.add(:client_id, 'Please select a valid client')

      # Prepare the other instance variables needed for the 'new' template
      @clients = current_user.clients.active
      @services = current_user.services.active

      # Render the 'new' template again with the error
      render :new, status: :unprocessable_entity
      return # This ensures the action stops here and does not attempt to save @bill or proceed further
    end

    respond_to do |format|
      if @bill.save
        format.html { redirect_to bill_path(@bill), notice: "Invoice ##{@bill.customer_bill_number} created. Check it and send it below." }
        format.json { render :show, status: :created, location: @bill }
      else
        puts @bill.errors.full_messages
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: @bill.errors, status: :unprocessable_entity }
      end
    end
  end

  def edit
    @services = Service.new
    @clients = current_user.clients.active
    @services = current_user.services.active

  end

  def update
    @clients = current_user.clients.active
    @services = current_user.services.active


    @bill.update(bill_params)
    redirect_to bill_path(@bill), notice: 'Invoice was successfully updated'
  end

  def destroy
    @bill.destroy
    redirect_to bills_path, notice: 'Invoice was successfully destroyed'
  end

  def update_status
    if @bill.update(status: params[:bill][:status])
      redirect_to bills_path, notice: 'Status updated successfully'
    else
      flash[:alert] = 'Failed to update status'
      render :index
    end
  end

  def download
    pdf = Prawn::Document.new
    pdf.text "Hello World"
    send_data(pdf.render,
        filename: "hello.pdf",
        type: "application/pdf")
  end

  def send_email
    @client = @bill.client

    # The send page lets the user adjust recipient, CC and subject before sending.
    if params[:bill].present?
      @bill.assign_attributes(params.require(:bill).permit(:client_email, :cc, :subject))
      if @bill.client_email.blank?
        redirect_to bill_path(@bill), alert: 'Please enter the email address to send the invoice to'
        return
      end
      @bill.save!
    end

    @bill.update(status: 'sent') if @bill.status.blank? || @bill.status == 'unsent'
    pdf_document = generate_pdf(@bill, current_user)
    UserMailer.send_bill_email(@bill, @client, current_user, pdf_document).deliver_now

    respond_to do |format|
      format.html { redirect_to bills_path, notice: 'Email sent successfully' }
      format.js
    end
  end

  def pdf
    pdf_document = generate_pdf(@bill, current_user)
    send_data(pdf_document.render, filename: "bill.pdf", type: "application/pdf", disposition: "inline")
  end

  private

  # Only ever load the signed-in user's own bills.
  def set_bill
    @bill = current_user.bills.find(params[:id])
  end

  def set_template
    @template = InvoiceTemplate.new(current_user)
    @last_bill = @template.last_bill
  end

  def generate_pdf(bill, user)
    client = bill.client

    Prawn::Document.new do |pdf|

    initial_y = pdf.cursor
    initialmove_y = 5
    address_x = 5
    invoice_header_x = 325
    lineheight_y = 18
    font_size = 9

    business_name = bill.user_business_name
    business_address = bill.user_street
    business_location = bill.user_city
    business_phone = bill.user_phone_number

    invoice_number = bill.customer_bill_number
    invoice_date = bill.bill_date
    invoice_currency = bill.currency

    bank_details1_x = 50
    bank_details2_x_title = 255
    bank_details2_x = 315
    bank_details3_x = 85
    bank_name = bill.user_bank_name
    bank_iban = bill.user_iban
    bank_bic = bill.user_bic
    bank_account_number = bill.user_account_number

    client_name = bill.client_name
    client_contact_name = bill.contact_name
    client_address = bill.client_address
    client_city = bill.client_city

    customer_id = client.id
    customer_terms = "30"

    bill_description = bill.description
    bill_days = bill.days_worked
    bill_rate = bill.rate
    bill_amount = bill.grand_total

    contact_text = "If you have any questions about this invoice, please contact"
    contact_details = "#{bill.user_fullname}, #{bill.user_phone_number}, #{bill.user_email}"

    pdf_width = pdf.bounds.width

    contact_text_width = pdf.width_of(contact_text)
    contact_details_width = pdf.width_of(contact_details, style: :bold)

    x_position = (pdf_width - contact_text_width) / 2
    x1_position = (pdf_width - contact_details_width) / 2


    pdf.move_down initialmove_y
    # user details
    pdf.text_box business_name, :at => [address_x,  pdf.cursor], size: 20, style: :bold, color: :"1C6DD0"
    pdf.move_down 40
    pdf.text_box business_address, :at => [address_x,  pdf.cursor]
    pdf.move_down lineheight_y
    pdf.text_box business_location, :at => [address_x,  pdf.cursor]
    pdf.move_down lineheight_y
    pdf.text_box "Phone: #{business_phone}", :at => [address_x,  pdf.cursor]

    last_measured_y = pdf.cursor

    pdf.move_up 80

    invoice_header_data = [
      ["INVOICE"],
    ]

    pdf.table(invoice_header_data, :position => invoice_header_x, :width => 215) do
      style(row(0..1).columns(0..1), :padding => [1, 5, 1, 5], :borders => [])
      style(row(0), :border_color => 'dddddd', :font_style => :bold, :text_color => '1C6DD0', :size => 30, :align => :right) # Increase the font size to 30 and align to the right
      style(column(1), :align => :right)
    end

    pdf.move_cursor_to pdf.bounds.height


    # pdf.text_box logopath, :width => 215, :position => :right
    pdf.move_cursor_to last_measured_y
    pdf.move_up 10

    invoice_header_data = [
      ["Invoice #", "Date"],
      [invoice_number, invoice_date],
    ]

    pdf.table(invoice_header_data, :position => invoice_header_x, :width => 215) do
      style(row(0..1).columns(0..1), :padding => [1, 5, 1, 5], :borders => [])
      style(row(0), :background_color => '1C6DD0', :border_color => 'dddddd', :font_style => :bold, :text_color => 'ffffff')
      style(column(1), :align => :right)
      style(row(0..1).columns(0..1), :align => :center) # Center the second row horizontally
    end

    pdf.move_down lineheight_y
    pdf.text_box "Bank", at: [address_x, pdf.cursor]
    pdf.text_box bank_name, at: [bank_details1_x, pdf.cursor]
    pdf.text_box "IBAN", at: [bank_details2_x_title, pdf.cursor]
    pdf.text_box bank_iban, at: [bank_details2_x, pdf.cursor]
    pdf.move_down 20
    pdf.text_box "BIC : ", at: [bank_details1_x, pdf.cursor]
    pdf.text_box bank_bic, at: [bank_details3_x, pdf.cursor]
    pdf.text_box "ACCT Nr.", at: [bank_details2_x_title, pdf.cursor]
    pdf.text_box bank_account_number, at: [bank_details2_x, pdf.cursor]
    pdf.move_down 35
    last_measured_y = pdf.cursor

    invoice_header_data = [
      ["Bill To"],
    ]

    pdf.table(invoice_header_data, :position => address_x, :width => 215) do
      style(row(0..1).columns(0..1), :padding => [1, 5, 1, 5], :borders => [])
      style(row(0), :background_color => '1C6DD0', :border_color => 'dddddd', :font_style => :bold, :text_color => 'ffffff')
      style(column(1), :align => :right)
      style(row(0..1).columns(0..1), :align => :left)
    end

    client_lineheight_y = 12
    client_details_style = { size: 10 }
    pdf.move_down 5
    pdf.text_box client_contact_name, at: [address_x, pdf.cursor], **client_details_style
    pdf.move_down client_lineheight_y
    pdf.text_box client_name, at: [address_x, pdf.cursor], **client_details_style
    pdf.move_down client_lineheight_y
    pdf.text_box client_address, at: [address_x, pdf.cursor], **client_details_style
    pdf.move_down client_lineheight_y
    pdf.text_box client_city, at: [address_x, pdf.cursor], **client_details_style

    pdf.move_cursor_to last_measured_y

    invoice_header_data = [
      ["Customer ID", "TERMS"],
      [customer_id, "#{customer_terms} days"],
    ]

      pdf.table(invoice_header_data, :position => invoice_header_x, :width => 215) do
      style(row(0..1).columns(0..1), :padding => [1, 5, 1, 5], :borders => [])
      style(row(0), :background_color => '1C6DD0', :border_color => 'dddddd', :font_style => :bold, :text_color => 'ffffff')
      style(column(1), :align => :right)
      style(row(0..1).columns(0..1), :align => :center) # Center the second row horizontally
    end

    pdf.move_down 70

    invoice_services_data = []

    bill.services.each do |service|
      service_description = service.description
      service_days = service.days_worked
      service_rate = service.rate
      service_amount = service.total_amount  # Assuming you have a method in Service model

      # Construct array for each service
      invoice_services_data << [service_description, service_days, service_rate, service_amount]
    end

    # Header for the table
    invoice_services_header = [["Description", "Days", "Daily rate", "Amount"]]

    # Combine header and service data
    invoice_services_data = invoice_services_header + invoice_services_data

    # Ensure total 13 rows
    empty_rows_needed = 13 - invoice_services_data.length
    empty_rows_needed.times { invoice_services_data << ["", "", "", ""] }

    pdf.table(invoice_services_data, :width => pdf.bounds.width) do
      style(row(1..-1).columns(0..-1), :padding => [4, 5, 4, 5], :borders => [:bottom], :border_color => 'dddddd')
      style(row(0), :background_color => '1C6DD0', :border_color => 'dddddd', :font_style => :bold, :text_color => 'ffffff') # Set text_color to white
      style(row(0).columns(0..-1), :borders => [:top, :bottom])
      style(row(0).columns(0), :borders => [:top, :left, :bottom])
      style(row(0).columns(-1), :borders => [:top, :right, :bottom])
      style(row(-1), :border_width => 2)
      style(column(2..-1), :align => :right)
      style(columns(0), :width => 255)
      style(columns(1), :width => 75)

      # Calculate the height of a single row based on the content in the first row
      single_row_height = row(1).height

      # Apply the same height to all rows (including empty ones)
      (1..13).each do |i|
        style(row(i), :height => single_row_height)
      end
    end

    thanks_address_x = 90
    pdf.move_down 10
    pdf.text_box "Thank you for your business!", at: [thanks_address_x, pdf.cursor]
    pdf.move_up 9
    invoice_services_totals_data = [
      ["Subtotal", bill_amount],
      ["Tax rate", "0.000%"],
      ["Tax", "-"],
      ["Total", "#{invoice_currency} #{bill_amount}"]
    ]

    pdf.table(invoice_services_totals_data, :position => invoice_header_x, :width => 215) do
      style(row(0..3).columns(0..1), :padding => [1, 5, 1, 5], :borders => [])
      style(column(0), :background_color => 'C2D9FF', :border_color => 'dddddd', )
      style(column(1), :background_color => 'E0F4FF', :border_color => 'dddddd', :align => :right)
      style(column(1), :align => :right)
      style(row(3), font_style: :bold)
    end

    pdf.move_down 35

    pdf.text_box contact_text, at: [x_position, pdf.cursor]
    pdf.move_down lineheight_y
    pdf.text_box contact_details, at: [x1_position, pdf.cursor], style: :bold
    end
  end


  def bill_params
    permitted = params.require(:bill).permit(:currency, :subject, :cc, :user_email, :user_fullname, :user_street, :user_bank_name, :user_iban,
    :user_phone_number, :user_city, :user_business_name, :user_account_number,
    :user_bic, :client_name, :client_address, :client_email, :client_phone, :client_city, :contact_name, :user_id,
    :client_id, :bill_date, :amount, :description, :days_worked, :rate, :status, service_ids: [],
    )
    # Only allow the user's own services on their bills.
    if permitted.key?(:service_ids)
      own_ids = current_user.services.ids.map(&:to_s)
      permitted[:service_ids] = Array(permitted[:service_ids]).map(&:to_s) & own_ids
    end
    permitted
  end
end
