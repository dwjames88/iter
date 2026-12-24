import Foundation

/// What a whole-library file says about itself before he sends it (DESIGN R18-8): the library file carries what a shared trip leaves out. The one
/// place the words live: Share Library on the phone, Export Library and Send Library to iPhone on the Mac read it.
public enum LibraryFileNotice {
    public static let text = "Includes booking links, confirmation numbers and stay notes."
}
