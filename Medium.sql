CREATE database Hospital;


use Hospital;


CREATE TABLE Patients (
    PatientID INT AUTO_INCREMENT PRIMARY KEY,
    FirstName VARCHAR(50) NOT NULL,
    LastName VARCHAR(50) NOT NULL,
    DOB DATE,
    Gender ENUM('Male', 'Female', 'Other'),
    Phone VARCHAR(20),
    Email VARCHAR(100) UNIQUE,
    Address VARCHAR(255)
);


CREATE TABLE Doctors (
    DoctorID INT AUTO_INCREMENT PRIMARY KEY,
    FirstName VARCHAR(50) NOT NULL,
    LastName VARCHAR(50) NOT NULL,
    Specialty VARCHAR(100),
    AvailableSlots INT
);

CREATE TABLE Appointments (
    AppointmentID INT AUTO_INCREMENT PRIMARY KEY,
    PatientID INT,
    DoctorID INT,
    AppointmentDate DATETIME,
    Status ENUM('Scheduled', 'Completed', 'Cancelled'),
    FOREIGN KEY (PatientID) REFERENCES Patients(PatientID) ON DELETE CASCADE,
    FOREIGN KEY (DoctorID) REFERENCES Doctors(DoctorID) ON DELETE CASCADE
);

CREATE TABLE Treatments (
    TreatmentID INT AUTO_INCREMENT PRIMARY KEY,
    AppointmentID INT,
    TreatmentType VARCHAR(100),
    Cost DECIMAL(10,2),
    Notes TEXT,
    FOREIGN KEY (AppointmentID) REFERENCES Appointments(AppointmentID) ON DELETE CASCADE
);


CREATE TABLE Billing (
    BillID INT AUTO_INCREMENT PRIMARY KEY,
    AppointmentID INT,
    PaymentStatus ENUM('Pending', 'Paid', 'Cancelled'),
    FOREIGN KEY (AppointmentID) REFERENCES Appointments(AppointmentID) ON DELETE CASCADE
);

ALTER TABLE Billing
ADD COLUMN TotalAmount DECIMAL(10,2) DEFAULT 0 AFTER AppointmentID;


DELIMITER $$

CREATE PROCEDURE BookAppointment(
    IN p_PatientID INT,
    IN p_DoctorID INT,
    IN p_AppointmentDate DATETIME
)
BEGIN
    DECLARE v_slots INT;

    -- Check doctor availability
    SELECT AvailableSlots INTO v_slots
    FROM Doctors
    WHERE DoctorID = p_DoctorID;

    IF v_slots IS NULL THEN
        SELECT 'Error: Doctor not found' AS Message;
    ELSEIF v_slots <= 0 THEN
        SELECT 'Error: No slots available' AS Message;
    ELSE
        -- Insert appointment
        INSERT INTO Appointments (PatientID, DoctorID, AppointmentDate, Status)
        VALUES (p_PatientID, p_DoctorID, p_AppointmentDate, 'Scheduled');

        -- Reduce slot count
        UPDATE Doctors
        SET AvailableSlots = AvailableSlots - 1
        WHERE DoctorID = p_DoctorID;

        SELECT CONCAT('Appointment booked successfully for Patient ', p_PatientID) AS Message;
    END IF;
END$$

DELIMITER ;

DELIMITER $$

CREATE PROCEDURE GenerateBill(
    IN p_PatientID INT
)
BEGIN
    DECLARE v_total DECIMAL(10,2);

    -- Calculate total cost of treatments for all appointments of this patient
    SELECT COALESCE(SUM(t.Cost), 0) INTO v_total
    FROM Treatments t
    JOIN Appointments a ON t.AppointmentID = a.AppointmentID
    WHERE a.PatientID = p_PatientID;

    -- Insert new bill
    INSERT INTO Billing (AppointmentID, PaymentStatus)
    SELECT a.AppointmentID, 'Pending'
    FROM Appointments a
    WHERE a.PatientID = p_PatientID;

    -- Return bill total
    SELECT v_total AS TotalAmount;
END$$

DELIMITER ;


DELIMITER $$

CREATE TRIGGER trg_after_appointment_insert
AFTER INSERT ON Appointments
FOR EACH ROW
BEGIN
    UPDATE Doctors
    SET AvailableSlots = AvailableSlots - 1
    WHERE DoctorID = NEW.DoctorID;
END$$

DELIMITER ;


DELIMITER $$

CREATE TRIGGER trg_after_treatment_insert
AFTER INSERT ON Treatments
FOR EACH ROW
BEGIN
    DECLARE v_total DECIMAL(10,2);

    -- Recalculate total cost for this appointment
    SELECT SUM(Cost) INTO v_total
    FROM Treatments
    WHERE AppointmentID = NEW.AppointmentID;

    -- Update the bill with new total
    UPDATE Billing
    SET TotalAmount = v_total
    WHERE AppointmentID = NEW.AppointmentID;
END$$

DELIMITER ;


INSERT INTO Patients (FirstName, LastName, DOB, Gender, Phone, Email, Address)
VALUES
('Ravi', 'Kumar', '1990-05-14', 'Male', '9876543210', 'ravi.kumar@example.com', 'Delhi'),
('Anita', 'Sharma', '1985-10-20', 'Female', '9812345678', 'anita.sharma@example.com', 'Mumbai'),
('John', 'Doe', '1992-03-12', 'Male', '9823456789', 'john.doe@example.com', 'Bangalore');


INSERT INTO Doctors (FirstName, LastName, Specialty, AvailableSlots)
VALUES
('Suresh', 'Mehta', 'Cardiologist', 5),
('Priya', 'Nair', 'Dentist', 3),
('Arun', 'Patel', 'General Physician', 4);

INSERT INTO Appointments (PatientID, DoctorID, AppointmentDate, Status)
VALUES
(1, 1, '2025-09-10 10:00:00', 'Scheduled'),
(2, 2, '2025-09-11 11:30:00', 'Completed'),
(3, 3, '2025-09-12 09:00:00', 'Scheduled');


INSERT INTO Treatments (AppointmentID, TreatmentType, Cost, Notes)
VALUES
(1, 'ECG Test', 1500.00, 'Routine heart check'),
(2, 'Dental Cleaning', 1200.00, 'Quarterly cleaning'),
(2, 'X-Ray', 800.00, 'Tooth alignment check'),
(3, 'General Checkup', 500.00, 'Annual health check');

INSERT INTO Billing (AppointmentID, TotalAmount, PaymentStatus)
VALUES
(1, 1500.00, 'Pending'),
(2, 2000.00, 'Paid'),
(3, 500.00, 'Pending');

SELECT * FROM Patients;
SELECT * FROM Doctors;
SELECT * FROM Appointments;
SELECT * FROM Treatments;
SELECT * FROM Billing;


SELECT 
    a.AppointmentID,
    a.AppointmentDate,
    a.Status,
    p.PatientID,
    CONCAT(p.FirstName, ' ', p.LastName) AS PatientName,
    d.DoctorID,
    CONCAT(d.FirstName, ' ', d.LastName) AS DoctorName,
    d.Specialty
FROM Appointments a
JOIN Patients p ON a.PatientID = p.PatientID
JOIN Doctors d ON a.DoctorID = d.DoctorID
ORDER BY a.AppointmentDate;



SELECT 
    p.PatientID,
    CONCAT(p.FirstName, ' ', p.LastName) AS PatientName,
    COALESCE(SUM(b.TotalAmount), 0) AS TotalBilling
FROM Patients p
LEFT JOIN Appointments a ON p.PatientID = a.PatientID
LEFT JOIN Billing b ON a.AppointmentID = b.AppointmentID
GROUP BY p.PatientID, PatientName
ORDER BY TotalBilling DESC;


SELECT 
    d.DoctorID,
    CONCAT(d.FirstName, ' ', d.LastName) AS DoctorName,
    t.TreatmentID,
    t.TreatmentType,
    t.Cost,
    a.AppointmentDate,
    CONCAT(p.FirstName, ' ', p.LastName) AS PatientName
FROM Doctors d
JOIN Appointments a ON d.DoctorID = a.DoctorID
JOIN Treatments t ON a.AppointmentID = t.AppointmentID
JOIN Patients p ON a.PatientID = p.PatientID
WHERE d.DoctorID = 2   -- change doctor ID as needed
ORDER BY a.AppointmentDate;

DELIMITER $$

CREATE PROCEDURE BookAppointmentWithTreatment(
    IN p_PatientID INT,
    IN p_DoctorID INT,
    IN p_AppointmentDate DATETIME,
    IN p_TreatmentType VARCHAR(100),
    IN p_Cost DECIMAL(10,2),
    IN p_Notes TEXT
)
BEGIN
    DECLARE v_slots INT;
    DECLARE v_appointment_id INT;

    START TRANSACTION;

    -- Step 1: Check doctor availability
    SELECT AvailableSlots INTO v_slots
    FROM Doctors
    WHERE DoctorID = p_DoctorID
    FOR UPDATE;

    -- Step 2: Rollback if doctor not found or no slots
    IF v_slots IS NULL THEN
        ROLLBACK;
        SELECT 'Error: Doctor not found' AS Message;
    ELSEIF v_slots <= 0 THEN
        ROLLBACK;
        SELECT 'Error: No slots available' AS Message;
    ELSE
        -- Step 3: Insert appointment
        INSERT INTO Appointments (PatientID, DoctorID, AppointmentDate, Status)
        VALUES (p_PatientID, p_DoctorID, p_AppointmentDate, 'Scheduled');

        SET v_appointment_id = LAST_INSERT_ID();

        -- Step 4: Insert treatment
        INSERT INTO Treatments (AppointmentID, TreatmentType, Cost, Notes)
        VALUES (v_appointment_id, p_TreatmentType, p_Cost, p_Notes);

        -- Step 5: Reduce doctor slot
        UPDATE Doctors
        SET AvailableSlots = AvailableSlots - 1
        WHERE DoctorID = p_DoctorID;

        -- Step 6: Insert billing record
        INSERT INTO Billing (AppointmentID, TotalAmount, PaymentStatus)
        VALUES (v_appointment_id, p_Cost, 'Pending');

        COMMIT;
        SELECT CONCAT('Appointment + Treatment booked successfully. AppointmentID = ', v_appointment_id) AS Message;
    END IF;
END$$

DELIMITER ;


CALL BookAppointmentWithTreatment(1, 2, '2025-09-06 10:00:00', 'Dental Checkup', 1500.00, 'First Visit');


-- Insert Patients
INSERT INTO Patients (Name, DOB, Gender, ContactInfo)
VALUES 
('John Doe', '1990-01-01', 'Male', '9876543210'),
('Jane Smith', '1985-05-10', 'Female', '9876543222');

-- Insert Doctors
INSERT INTO Doctors (Name, Specialty, AvailableSlots)
VALUES
('Dr. Watson', 'Dentist', 3),
('Dr. Strange', 'Cardiologist', 2);


CALL BookAppointmentWithTreatment(
    1,                    -- PatientID = John Doe
    1,                    -- DoctorID = Dr. Watson
    '2025-09-06 10:00:00', -- Appointment date
    'Dental Cleaning',    -- TreatmentType
    1200.00,              -- Cost
    'First visit'         -- Notes
);

-- Check appointments
SELECT * FROM Appointments;

-- Check treatments
SELECT * FROM Treatments;

-- Check billing
SELECT * FROM Billing;

-- Check doctor slots
SELECT * FROM Doctors;


-- First reduce doctor slots to 0
UPDATE Doctors SET AvailableSlots = 0 WHERE DoctorID = 2;

-- Try booking with Dr. Strange
CALL BookAppointmentWithTreatment(
    2,
    2,
    '2025-09-07 11:00:00',
    'Heart Checkup',
    2000.00,
    'Routine exam'
);


CALL BookAppointmentWithTreatment(
    1,
    99,  -- Non-existing doctor
    '2025-09-07 12:00:00',
    'General Checkup',
    1000.00,
    'N/A'
);


