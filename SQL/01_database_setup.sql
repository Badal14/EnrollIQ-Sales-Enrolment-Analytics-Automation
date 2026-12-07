CREATE DATABASE IF NOT EXISTS enrolliq;

USE enrolliq;

SHOW DATABASES;

------------------------------------------------------------------
-- 1.[Create counsellors table] This table stores information about sales employees responsible 
-- for contacting potential students and converting leads into paid enrolments.

CREATE TABLE counsellors (
    counsellor_id INT PRIMARY KEY AUTO_INCREMENT,
    counsellor_name VARCHAR(100) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    city VARCHAR(50) NOT NULL,
    joining_date DATE NOT NULL
);

-------------------------------------------------------------
-- 2. [Create courses table] This table stores the professional courses offered by the educational organization. 

CREATE TABLE courses (
    course_id INT PRIMARY KEY AUTO_INCREMENT,
    course_name VARCHAR(100) NOT NULL UNIQUE,
    duration_months INT NOT NULL,
    course_fee DECIMAL(10,2) NOT NULL,
    learning_mode ENUM(
        'Online',
        'Offline',
        'Hybrid'
    ) NOT NULL,

    CHECK (course_fee > 0),
    CHECK (duration_months > 0)
);

--------------------------------------------------------------
-- 3. [Create leads table] This is the main table of the project. It stores student enquiries,
--  lead sources, assigned counsellors, interested courses and follow-up information.

CREATE TABLE leads (
    lead_id INT PRIMARY KEY AUTO_INCREMENT,
    student_name VARCHAR(100) NOT NULL,
    email VARCHAR(100),
    phone VARCHAR(15),
    city VARCHAR(50) NOT NULL,
    lead_source VARCHAR(50) NOT NULL,
    course_id INT NOT NULL,
    counsellor_id INT NOT NULL,
    lead_date DATE NOT NULL,

    lead_status ENUM(
        'New',
        'Contacted',
        'Qualified',
        'Negotiation',
        'Enrolled',
        'Lost'
    ) DEFAULT 'New' NOT NULL,

    last_contact_date DATE,
    next_followup_date DATE,

    FOREIGN KEY (course_id)
        REFERENCES courses(course_id),

    FOREIGN KEY (counsellor_id)
        REFERENCES counsellors(counsellor_id),

    CHECK (last_contact_date >= lead_date),
    CHECK (next_followup_date >= lead_date)
);

--------------------------------------------------------------
-- 4. [Create enrolments table] This table stores confirmed admissions, course fees, 
-- discounts, payments and outstanding payment information
 
CREATE TABLE enrolments (
    enrolment_id INT PRIMARY KEY AUTO_INCREMENT,
    lead_id INT NOT NULL UNIQUE,
    enrolment_date DATE NOT NULL,
    course_fee DECIMAL(10,2) NOT NULL,
    discount_amount DECIMAL(10,2) DEFAULT 0 NOT NULL,
    amount_paid DECIMAL(10,2) DEFAULT 0 NOT NULL,

    payment_method ENUM(
        'UPI',
        'Credit Card',
        'Debit Card',
        'Net Banking',
        'Bank Transfer',
        'EMI',
        'Cash'
    ),

    payment_due_date DATE,

    FOREIGN KEY (lead_id)
        REFERENCES leads(lead_id),

    CHECK (course_fee > 0),
    CHECK (discount_amount >= 0),
    CHECK (discount_amount <= course_fee),
    CHECK (amount_paid >= 0),
    CHECK (amount_paid <= course_fee - discount_amount),
    CHECK (payment_due_date >= enrolment_date)
);

--------------------------------------------------------------------
-- 5. [Create sales_targets table] This table allows us to compare actual sales performance 
-- against monthly targets assigned to each counsellor.
 
CREATE TABLE sales_targets (
    target_id INT PRIMARY KEY AUTO_INCREMENT,
    counsellor_id INT NOT NULL,
    target_month DATE NOT NULL,
    enrolment_target INT NOT NULL,
    revenue_target DECIMAL(12,2) NOT NULL,

    FOREIGN KEY (counsellor_id)
        REFERENCES counsellors(counsellor_id),

    UNIQUE (counsellor_id, target_month),

    CHECK (enrolment_target > 0),
    CHECK (revenue_target > 0),
    CHECK (DAYOFMONTH(target_month) = 1)
);

--------------------------------------------------------------------------
-- 6. [Create indexes] Indexes will improve query performance when filtering, joining and analyzing records.

CREATE INDEX idx_lead_date
ON leads(lead_date);

CREATE INDEX idx_lead_status
ON leads(lead_status);

CREATE INDEX idx_lead_source
ON leads(lead_source);

CREATE INDEX idx_lead_city
ON leads(city);

CREATE INDEX idx_followup_date
ON leads(next_followup_date);

CREATE INDEX idx_enrolment_date
ON enrolments(enrolment_date);