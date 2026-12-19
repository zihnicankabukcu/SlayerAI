import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - UIKit folder picker and keyboard input
struct FolderPicker: UIViewControllerRepresentable {
    var onPick:(URL)->Void
    var onCancel:()->Void
    func makeUIViewController(context:Context)->UIDocumentPickerViewController {
        let picker=UIDocumentPickerViewController(forOpeningContentTypes:[.folder],asCopy:false)
        picker.delegate=context.coordinator;picker.allowsMultipleSelection=false;return picker
    }
    func updateUIViewController(_ vc:UIDocumentPickerViewController,context:Context) {}
    func makeCoordinator()->Coordinator {Coordinator(self)}
    final class Coordinator:NSObject,UIDocumentPickerDelegate {
        let parent:FolderPicker
        init(_ parent:FolderPicker){self.parent=parent}
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]) {if let u=urls.first{parent.onPick(u)}else{parent.onCancel()}}
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){parent.onCancel()}
    }
}
struct NativeTextField:UIViewRepresentable {
    @Binding var text:String
    var placeholder:String="Komut giriniz..."
    var onSubmit:()->Void = {}
    func makeUIView(context:Context)->UITextField {
        let field=UITextField();field.delegate=context.coordinator;field.text=text
        field.textColor = .white;field.tintColor = .cyan;field.font = .systemFont(ofSize:17)
        field.borderStyle = .roundedRect;field.backgroundColor=UIColor(white:0.08,alpha:1)
        field.keyboardAppearance = .dark;field.returnKeyType = .send
        field.autocorrectionType = .no;field.autocapitalizationType = .none
        field.attributedPlaceholder=NSAttributedString(string:placeholder,attributes:[.foregroundColor:UIColor.gray])
        field.addTarget(context.coordinator,action:#selector(Coordinator.changed(_:)),for:.editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return field
    }
    func updateUIView(_ field:UITextField,context:Context){context.coordinator.parent=self;if field.text != text && field.markedTextRange == nil{field.text=text}}
    func makeCoordinator()->Coordinator{Coordinator(self)}
    final class Coordinator:NSObject,UITextFieldDelegate {
        var parent:NativeTextField
        init(_ parent:NativeTextField){self.parent=parent}
        @objc func changed(_ field:UITextField){parent.text=field.text ?? ""}
        func textFieldShouldReturn(_ field:UITextField)->Bool{parent.text=field.text ?? "";parent.onSubmit();return false}
    }
}

