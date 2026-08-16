package turso

Busy :: struct {
	message: string,
}

Interrupt :: struct {
	message: string,
}

Constraint :: struct {
	message: string,
}

Misuse :: struct {
	message: string,
}

Read_Only :: struct {
	message: string,
}

Database_Full :: struct {
	message: string,
}

Not_A_Db :: struct {
	message: string,
}

Corrupt :: struct {
	message: string,
}

Io_Err :: struct {
	message: string,
}

Generic :: struct {
	code:    Status_Code,
	message: string,
}

// Error is nil on success. OK, DONE, ROW, and IO are statuses, not errors.
Error :: union {
	Busy,
	Interrupt,
	Constraint,
	Misuse,
	Read_Only,
	Database_Full,
	Not_A_Db,
	Corrupt,
	Io_Err,
	Generic,
}

status_to_error :: proc(code: Status_Code, message: string) -> Error {
	switch code {
	case .Ok, .Done, .Row, .Io:
		return nil
	case .Busy, .Busy_Snapshot:
		return Busy{message}
	case .Interrupt:
		return Interrupt{message}
	case .Constraint:
		return Constraint{message}
	case .Misuse:
		return Misuse{message}
	case .Read_Only:
		return Read_Only{message}
	case .Database_Full:
		return Database_Full{message}
	case .Not_A_Db:
		return Not_A_Db{message}
	case .Corrupt:
		return Corrupt{message}
	case .Io_Err:
		return Io_Err{message}
	case .Error:
		return Generic{code, message}
	}
	return Generic{code, message}
}

error_message :: proc(err: Error) -> string {
	switch e in err {
	case Busy:
		return e.message
	case Interrupt:
		return e.message
	case Constraint:
		return e.message
	case Misuse:
		return e.message
	case Read_Only:
		return e.message
	case Database_Full:
		return e.message
	case Not_A_Db:
		return e.message
	case Corrupt:
		return e.message
	case Io_Err:
		return e.message
	case Generic:
		return e.message
	}
	return ""
}
