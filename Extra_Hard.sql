CREATE DATABASE IF NOT EXISTS marketplace_db;

USE marketplace_db;


-- 2. Lookup tables (normalize small enumerations)
CREATE TABLE Roles (
    RoleID TINYINT UNSIGNED PRIMARY KEY,
    RoleName VARCHAR(20) NOT NULL UNIQUE
);

CREATE TABLE OrderStatuses (
    OrderStatusID TINYINT UNSIGNED PRIMARY KEY,
    StatusName VARCHAR(30) NOT NULL UNIQUE
);

CREATE TABLE PaymentMethods (
    PaymentMethodID TINYINT UNSIGNED PRIMARY KEY,
    MethodName VARCHAR(30) NOT NULL UNIQUE
);

CREATE TABLE PaymentStatuses (
    PaymentStatusID TINYINT UNSIGNED PRIMARY KEY,
    StatusName VARCHAR(30) NOT NULL UNIQUE
);

CREATE TABLE Categories (
    CategoryID INT AUTO_INCREMENT PRIMARY KEY,
    CategoryName VARCHAR(100) NOT NULL UNIQUE
);

-- 3. Core tables
CREATE TABLE Users (
    UserID INT AUTO_INCREMENT PRIMARY KEY,
    Name VARCHAR(150) NOT NULL,
    Email VARCHAR(255) NOT NULL UNIQUE,
    RoleID TINYINT UNSIGNED NOT NULL,
    CreatedAt DATETIME DEFAULT CURRENT_TIMESTAMP,
    UpdatedAt DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (RoleID) REFERENCES Roles(RoleID)
) ENGINE=InnoDB;

CREATE TABLE Vendors (
    VendorID INT AUTO_INCREMENT PRIMARY KEY,
    UserID INT NOT NULL UNIQUE, -- one-to-one: a vendor is a user
    CompanyName VARCHAR(255) NOT NULL,
    AvgRating DECIMAL(3,2) DEFAULT NULL, -- computed/maintained via triggers or batch job
    CreatedAt DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (UserID) REFERENCES Users(UserID) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE Products (
    ProductID INT AUTO_INCREMENT PRIMARY KEY,
    VendorID INT NOT NULL,
    CategoryID INT DEFAULT NULL,
    Name VARCHAR(255) NOT NULL,
    Description TEXT,
    Price DECIMAL(12,2) NOT NULL CHECK (Price >= 0),
    StockQty INT NOT NULL DEFAULT 0 CHECK (StockQty >= 0),
    IsActive BOOLEAN NOT NULL DEFAULT TRUE,
    CreatedAt DATETIME DEFAULT CURRENT_TIMESTAMP,
    UpdatedAt DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (VendorID) REFERENCES Vendors(VendorID) ON DELETE CASCADE,
    FOREIGN KEY (CategoryID) REFERENCES Categories(CategoryID)
) ENGINE=InnoDB;

-- Orders placed by customers
CREATE TABLE Orders (
    OrderID INT AUTO_INCREMENT PRIMARY KEY,
    CustomerID INT NOT NULL, -- refers to Users
    OrderDate DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    OrderStatusID TINYINT UNSIGNED NOT NULL,
    ShippingAddress TEXT,
    TotalAmount DECIMAL(12,2) NOT NULL DEFAULT 0, -- maintained by app or triggers
    FOREIGN KEY (CustomerID) REFERENCES Users(UserID) ON DELETE RESTRICT,
    FOREIGN KEY (OrderStatusID) REFERENCES OrderStatuses(OrderStatusID)
) ENGINE=InnoDB;

-- Items per order (normalized)
CREATE TABLE OrderItems (
    OrderItemID INT AUTO_INCREMENT PRIMARY KEY,
    OrderID INT NOT NULL,
    ProductID INT NOT NULL,
    VendorID INT NOT NULL, -- denormalized for quick vendor reporting (keeps historical snapshot)
    Quantity INT NOT NULL CHECK (Quantity > 0),
    ItemPrice DECIMAL(12,2) NOT NULL CHECK (ItemPrice >= 0), -- price at time of order
    LineTotal DECIMAL(14,2) GENERATED ALWAYS AS (Quantity * ItemPrice) STORED,
    FOREIGN KEY (OrderID) REFERENCES Orders(OrderID) ON DELETE CASCADE,
    FOREIGN KEY (ProductID) REFERENCES Products(ProductID),
    FOREIGN KEY (VendorID) REFERENCES Vendors(VendorID)
) ENGINE=InnoDB;

-- Payments for orders
CREATE TABLE Payments (
    PaymentID INT AUTO_INCREMENT PRIMARY KEY,
    OrderID INT NOT NULL UNIQUE, -- 1:1 for simplicity; change if partial payments allowed
    Amount DECIMAL(12,2) NOT NULL CHECK (Amount >= 0),
    PaymentMethodID TINYINT UNSIGNED NOT NULL,
    PaymentStatusID TINYINT UNSIGNED NOT NULL,
    TransactionRef VARCHAR(255),
    PaidAt DATETIME DEFAULT NULL,
    FOREIGN KEY (OrderID) REFERENCES Orders(OrderID) ON DELETE CASCADE,
    FOREIGN KEY (PaymentMethodID) REFERENCES PaymentMethods(PaymentMethodID),
    FOREIGN KEY (PaymentStatusID) REFERENCES PaymentStatuses(PaymentStatusID)
) ENGINE=InnoDB;

-- Product reviews by customers
CREATE TABLE Reviews (
    ReviewID INT AUTO_INCREMENT PRIMARY KEY,
    ProductID INT NOT NULL,
    CustomerID INT NOT NULL,
    Rating TINYINT UNSIGNED NOT NULL CHECK (Rating BETWEEN 1 AND 5),
    Comment TEXT,
    ReviewDate DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (ProductID) REFERENCES Products(ProductID) ON DELETE CASCADE,
    FOREIGN KEY (CustomerID) REFERENCES Users(UserID) ON DELETE CASCADE,
    UNIQUE (ProductID, CustomerID) -- one review per product per customer
) ENGINE=InnoDB;

-- Monthly commissions per vendor (precomputed)
CREATE TABLE Commissions (
    CommissionID INT AUTO_INCREMENT PRIMARY KEY,
    VendorID INT NOT NULL,
    YearMonth CHAR(7) NOT NULL, -- format 'YYYY-MM'
    TotalSales DECIMAL(14,2) NOT NULL DEFAULT 0,
    CommissionAmount DECIMAL(14,2) NOT NULL DEFAULT 0,
    ComputedAt DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (VendorID) REFERENCES Vendors(VendorID),
    UNIQUE (VendorID, YearMonth)
) ENGINE=InnoDB;

-- Audit log: store user actions for security/compliance
CREATE TABLE AuditLog (
    LogID BIGINT AUTO_INCREMENT PRIMARY KEY,
    UserID INT NULL,
    Action VARCHAR(100) NOT NULL,
    TableAffected VARCHAR(100) NULL,
    RowID VARCHAR(100) NULL,
    Details JSON NULL,
    CreatedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (UserID) REFERENCES Users(UserID)
) ENGINE=InnoDB;

-- 4. Indexes to speed common queries
CREATE INDEX idx_products_vendor ON Products (VendorID);
CREATE INDEX idx_products_category ON Products (CategoryID);
CREATE INDEX idx_orderitems_order ON OrderItems (OrderID);
CREATE INDEX idx_orderitems_product ON OrderItems (ProductID);
CREATE INDEX idx_orders_customer ON Orders (CustomerID);
CREATE INDEX idx_reviews_product ON Reviews (ProductID);
CREATE INDEX idx_commissions_vendor_ym ON Commissions (VendorID, YearMonth);

-- 5. Seed lookup data (roles, statuses, payment methods)
INSERT INTO Roles (RoleID, RoleName) VALUES
(1, 'Admin'), (2, 'Vendor'), (3, 'Customer');

INSERT INTO OrderStatuses (OrderStatusID, StatusName) VALUES
(1, 'Pending'), (2, 'Confirmed'), (3, 'Shipped'), (4, 'Delivered'), (5, 'Cancelled'), (6, 'Returned');

INSERT INTO PaymentMethods (PaymentMethodID, MethodName) VALUES
(1, 'Credit Card'), (2, 'Debit Card'), (3, 'NetBanking'), (4, 'UPI'), (5, 'Cash On Delivery');

INSERT INTO PaymentStatuses (PaymentStatusID, StatusName) VALUES
(1, 'Pending'), (2, 'Completed'), (3, 'Failed'), (4, 'Refunded');

-- Optional: sample categories
INSERT INTO Categories (CategoryName) VALUES ('Electronics'), ('Books'), ('Home & Kitchen'), ('Fashion');


DELIMITER $$

CREATE PROCEDURE PlaceOrder(
    IN p_CustomerID INT,
    IN p_ProductID INT,
    IN p_Quantity INT
)
BEGIN
    DECLARE v_stock INT;
    DECLARE v_price DECIMAL(10,2);
    DECLARE v_order_id INT;
    DECLARE v_total DECIMAL(10,2);

    START TRANSACTION;

    -- Step 1: Check stock
    SELECT StockQty, Price
    INTO v_stock, v_price
    FROM Products
    WHERE ProductID = p_ProductID
    FOR UPDATE;

    IF v_stock IS NULL THEN
        ROLLBACK;
        SELECT 'Error: Product not found' AS Message;
    ELSEIF v_stock < p_Quantity THEN
        ROLLBACK;
        SELECT 'Error: Insufficient stock' AS Message;
    ELSE
        -- Step 2: Create order
        INSERT INTO Orders (CustomerID, OrderDate, Status)
        VALUES (p_CustomerID, NOW(), 'Pending');
        SET v_order_id = LAST_INSERT_ID();

        -- Step 3: Insert order item
        INSERT INTO OrderItems (OrderID, ProductID, Quantity, ItemPrice)
        VALUES (v_order_id, p_ProductID, p_Quantity, v_price);

        -- Step 4: Update stock
        UPDATE Products
        SET StockQty = StockQty - p_Quantity
        WHERE ProductID = p_ProductID;

        -- Step 5: Insert payment (default Pending)
        SET v_total = v_price * p_Quantity;
        INSERT INTO Payments (OrderID, Amount, Method, Status)
        VALUES (v_order_id, v_total, 'COD', 'Pending');

        -- Step 6: Log action
        INSERT INTO AuditLog (UserID, Action, TableAffected, Timestamp)
        VALUES (p_CustomerID, 'Placed Order', 'Orders', NOW());

        COMMIT;
        SELECT CONCAT('Order placed successfully. OrderID = ', v_order_id) AS Message;
    END IF;
END$$

DELIMITER ;


DELIMITER $$

CREATE PROCEDURE CalculateCommission(
    IN p_VendorID INT,
    IN p_Month VARCHAR(7) -- Format: 'YYYY-MM'
)
BEGIN
    DECLARE v_total_sales DECIMAL(12,2);
    DECLARE v_commission DECIMAL(12,2);

    -- Step 1: Calculate total sales
    SELECT SUM(oi.Quantity * oi.ItemPrice)
    INTO v_total_sales
    FROM OrderItems oi
    JOIN Products p ON oi.ProductID = p.ProductID
    JOIN Orders o ON oi.OrderID = o.OrderID
    WHERE p.VendorID = p_VendorID
      AND DATE_FORMAT(o.OrderDate, '%Y-%m') = p_Month
      AND o.Status = 'Completed';

    IF v_total_sales IS NULL THEN
        SET v_total_sales = 0;
    END IF;

    -- Step 2: Calculate commission (10%)
    SET v_commission = v_total_sales * 0.10;

    -- Step 3: Insert into Commissions
    INSERT INTO Commissions (VendorID, Month, TotalSales, CommissionAmount)
    VALUES (p_VendorID, p_Month, v_total_sales, v_commission);
END$$

DELIMITER ;



DELIMITER $$

CREATE PROCEDURE AddReview(
    IN p_CustomerID INT,
    IN p_ProductID INT,
    IN p_Rating INT,
    IN p_Comment TEXT
)
BEGIN
    DECLARE v_count INT;

    -- Step 1: Check if the customer purchased this product
    SELECT COUNT(*)
    INTO v_count
    FROM Orders o
    JOIN OrderItems oi ON o.OrderID = oi.OrderID
    WHERE o.CustomerID = p_CustomerID
      AND oi.ProductID = p_ProductID
      AND o.Status = 'Completed';

    -- Step 2: Validate
    IF v_count = 0 THEN
        SELECT 'Error: Customer has not purchased this product' AS Message;
    ELSE
        -- Step 3: Insert review
        INSERT INTO Reviews (ProductID, CustomerID, Rating, Comment, ReviewDate)
        VALUES (p_ProductID, p_CustomerID, p_Rating, p_Comment, NOW());

        SELECT 'Review added successfully' AS Message;
    END IF;
END$$

DELIMITER ;

DELIMITER $$

CREATE TRIGGER trg_before_orderitem_insert
BEFORE INSERT ON OrderItems
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;

    -- Get current stock
    SELECT StockQty INTO v_stock
    FROM Products
    WHERE ProductID = NEW.ProductID
    FOR UPDATE;

    -- If no stock → block insert
    IF v_stock IS NULL OR v_stock < NEW.Quantity THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Error: Insufficient stock for this product';
    ELSE
        -- Deduct stock
        UPDATE Products
        SET StockQty = StockQty - NEW.Quantity
        WHERE ProductID = NEW.ProductID;
    END IF;
END$$

DELIMITER ;

DELIMITER $$

CREATE TRIGGER trg_after_product_update
AFTER UPDATE ON Products
FOR EACH ROW
BEGIN
    -- Only log if something actually changed
    IF OLD.Price <> NEW.Price 
       OR OLD.StockQty <> NEW.StockQty 
       OR OLD.Name <> NEW.Name THEN

        INSERT INTO AuditLog (UserID, `Action`, TableAffected, `Timestamp`)
        VALUES (NULL, CONCAT('Product Updated: ', NEW.ProductID), 'Products', NOW());

    END IF;
END$$

DELIMITER ;


DELIMITER $$

CREATE TRIGGER trg_after_review_insert
AFTER INSERT ON Reviews
FOR EACH ROW
BEGIN
    DECLARE v_avg_rating DECIMAL(3,2);

    -- Calculate new average rating
    SELECT AVG(Rating)
    INTO v_avg_rating
    FROM Reviews
    WHERE ProductID = NEW.ProductID;

    -- Update product’s rating
    UPDATE Products
    SET Rating = v_avg_rating
    WHERE ProductID = NEW.ProductID;
END$$

DELIMITER ;


DELIMITER $$

CREATE PROCEDURE PlaceOrderWithPayment(
    IN p_CustomerID INT,
    IN p_ProductID INT,
    IN p_Quantity INT,
    IN p_PaymentMethod VARCHAR(50)
)
BEGIN
    DECLARE v_stock INT;
    DECLARE v_price DECIMAL(10,2);
    DECLARE v_order_id INT;
    DECLARE v_total DECIMAL(10,2);

    -- Start transaction
    START TRANSACTION;

    -- Step 1: Validate stock
    SELECT StockQty, Price
    INTO v_stock, v_price
    FROM Products
    WHERE ProductID = p_ProductID
    FOR UPDATE;

    IF v_stock IS NULL THEN
        ROLLBACK;
        SELECT 'Error: Product not found' AS Message;
    ELSEIF v_stock < p_Quantity THEN
        ROLLBACK;
        SELECT 'Error: Insufficient stock' AS Message;
    ELSE
        -- Step 2: Insert order
        INSERT INTO Orders (CustomerID, OrderDate, Status)
        VALUES (p_CustomerID, NOW(), 'Pending');
        SET v_order_id = LAST_INSERT_ID();

        -- Step 3: Insert order item
        INSERT INTO OrderItems (OrderID, ProductID, Quantity, ItemPrice)
        VALUES (v_order_id, p_ProductID, p_Quantity, v_price);

        -- Step 4: Update stock
        UPDATE Products
        SET StockQty = StockQty - p_Quantity
        WHERE ProductID = p_ProductID;

        -- Step 5: Insert payment
        SET v_total = v_price * p_Quantity;
        INSERT INTO Payments (OrderID, Amount, Method, Status)
        VALUES (v_order_id, v_total, p_PaymentMethod, 'Pending');

        -- Step 6: Log action
        INSERT INTO AuditLog (UserID, `Action`, TableAffected, `Timestamp`)
        VALUES (p_CustomerID, 'Placed Order with Payment', 'Orders', NOW());

        -- Commit transaction
        COMMIT;
        SELECT CONCAT('Order placed successfully. OrderID = ', v_order_id) AS Message;
    END IF;
END$$

DELIMITER ;


DELIMITER $$

CREATE PROCEDURE CalculateMonthlyCommissions(
    IN p_Month VARCHAR(7) -- Format: 'YYYY-MM'
)
BEGIN
    DECLARE done INT DEFAULT FALSE;
    DECLARE v_vendor_id INT;
    DECLARE v_total_sales DECIMAL(12,2);
    DECLARE v_commission DECIMAL(12,2);

    -- Cursor for all vendors
    DECLARE cur CURSOR FOR
        SELECT VendorID FROM Vendors;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;

    START TRANSACTION;

    OPEN cur;
    read_loop: LOOP
        FETCH cur INTO v_vendor_id;
        IF done THEN
            LEAVE read_loop;
        END IF;

        -- Step 1: Calculate sales
        SELECT SUM(oi.Quantity * oi.ItemPrice)
        INTO v_total_sales
        FROM OrderItems oi
        JOIN Products p ON oi.ProductID = p.ProductID
        JOIN Orders o ON oi.OrderID = o.OrderID
        WHERE p.VendorID = v_vendor_id
          AND DATE_FORMAT(o.OrderDate, '%Y-%m') = p_Month
          AND o.Status = 'Completed';

        IF v_total_sales IS NULL THEN
            SET v_total_sales = 0;
        END IF;

        -- Step 2: Calculate commission (10%)
        SET v_commission = v_total_sales * 0.10;

        -- Step 3: Insert commission record
        INSERT INTO Commissions (VendorID, Month, TotalSales, CommissionAmount)
        VALUES (v_vendor_id, p_Month, v_total_sales, v_commission);

    END LOOP;

    CLOSE cur;

    -- Commit all commission inserts together
    COMMIT;
END$$

DELIMITER ;


SELECT 
    p.ProductID,
    p.Name AS ProductName,
    v.CompanyName AS Vendor,
    SUM(oi.Quantity * oi.ItemPrice) AS TotalSales
FROM OrderItems oi
JOIN Products p ON oi.ProductID = p.ProductID
JOIN Vendors v ON p.VendorID = v.VendorID
JOIN Orders o ON oi.OrderID = o.OrderID
WHERE o.Status = 'Completed'
GROUP BY p.ProductID, p.Name, v.CompanyName
ORDER BY TotalSales DESC
LIMIT 5;


SELECT 
    v.VendorID,
    v.CompanyName,
    DATE_FORMAT(o.OrderDate, '%Y-%m') AS Month,
    SUM(oi.Quantity * oi.ItemPrice) AS TotalSales,
    SUM(oi.Quantity * oi.ItemPrice) * 0.10 AS CommissionAmount
FROM Vendors v
JOIN Products p ON v.VendorID = p.VendorID
JOIN OrderItems oi ON p.ProductID = oi.ProductID
JOIN Orders o ON oi.OrderID = o.OrderID
WHERE o.Status = 'Completed'
GROUP BY v.VendorID, v.CompanyName, DATE_FORMAT(o.OrderDate, '%Y-%m')
ORDER BY Month DESC, TotalSales DESC;


SELECT 
    u.UserID,
    u.Name AS CustomerName,
    COUNT(o.OrderID) AS TotalOrders
FROM Users u
JOIN Orders o ON u.UserID = o.CustomerID
WHERE o.Status = 'Completed'
GROUP BY u.UserID, u.Name
ORDER BY TotalOrders DESC
LIMIT 5;


SELECT 
    u.UserID,
    u.Name AS CustomerName,
    SUM(oi.Quantity * oi.ItemPrice) AS TotalSpent
FROM Users u
JOIN Orders o ON u.UserID = o.CustomerID
JOIN OrderItems oi ON o.OrderID = oi.OrderID
WHERE o.Status = 'Completed'
GROUP BY u.UserID, u.Name
ORDER BY TotalSpent DESC
LIMIT 5;


SELECT 
    p.ProductID,
    p.Name AS ProductName,
    AVG(r.Rating) AS AvgRating,
    COUNT(r.ReviewID) AS TotalReviews
FROM Products p
LEFT JOIN Reviews r ON p.ProductID = r.ProductID
GROUP BY p.ProductID, p.Name
ORDER BY AvgRating DESC;


SELECT 
    v.VendorID,
    v.CompanyName,
    AVG(r.Rating) AS AvgVendorRating,
    COUNT(r.ReviewID) AS TotalReviews
FROM Vendors v
JOIN Products p ON v.VendorID = p.VendorID
LEFT JOIN Reviews r ON p.ProductID = r.ProductID
GROUP BY v.VendorID, v.CompanyName
ORDER BY AvgVendorRating DESC;


